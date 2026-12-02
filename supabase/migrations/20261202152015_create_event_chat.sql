-- The chat of an event (G3): one group conversation per event, for its
-- accepted members.
--
-- Rules (validated, provisional):
-- - a member reads the messages sent since they arrived, not before;
-- - leaving the event, or being removed from it, leaves the chat and its
--   history; joining again starts it over from the return;
-- - blocks do not apply inside the event, in its chat too;
-- - the messages of a suspended member are hidden;
-- - the chat lives as long as the event: members still write during the
--   7 days after it ends, then both are deleted;
-- - no automatic messages ("X joined") and no notification of messages
--   for now (push notifications later).
--
-- Writing, deleting and reading go through the functions of
-- create_messaging, which already work for any conversation: membership
-- of the conversation follows the accepted members of the event.

-- The conversation of an event ----------------------------------------------------

-- Deleted with its event (cancelled, or purged after it ended), messages
-- included.
alter table public.conversations
  add column group_id uuid unique
    references public.groups (id) on delete cascade,
  drop constraint conversations_check,
  add constraint conversations_check check (
    (
      kind = 'private'
      and user_a is not null
      and user_b is not null
      and user_a < user_b
      and group_id is null
    )
    or (
      kind = 'group'
      and user_a is null
      and user_b is null
      and group_id is not null
    )
  );

-- Every event gets its conversation when created.
create function private.create_group_conversation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.conversations (kind, group_id)
  values ('group', new.id);
  return null;
end;
$$;

revoke all on function private.create_group_conversation() from public;

create trigger on_group_created_create_conversation
  after insert on public.groups
  for each row execute function private.create_group_conversation();

-- The accepted members of an event are the members of its conversation:
-- they enter it when accepted (joining an open event, a request accepted,
-- the organizer creating it), from that moment, and leave it when they
-- leave the event, are removed, hand it over or delete their account.
create function private.sync_group_conversation_members()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op <> 'INSERT' and old.status = 'accepted'
    and (tg_op = 'DELETE' or new.status <> 'accepted')
  then
    delete from public.conversation_members as member
    using public.conversations as conversation
    where conversation.group_id = old.group_id
      and member.conversation_id = conversation.id
      and member.user_id = old.user_id;
  end if;

  if tg_op <> 'DELETE' and new.status = 'accepted'
    and (tg_op = 'INSERT' or old.status <> 'accepted')
  then
    insert into public.conversation_members (conversation_id, user_id)
    select conversation.id, new.user_id
    from public.conversations as conversation
    where conversation.group_id = new.group_id
    on conflict do nothing;
  end if;

  return null;
end;
$$;

revoke all on function private.sync_group_conversation_members()
  from public;

create trigger on_group_member_changed_sync_conversation
  after insert or update of status or delete on public.group_members
  for each row execute function private.sync_group_conversation_members();

-- The events created before this migration, with their accepted members.
insert into public.conversations (kind, group_id)
select 'group', event.id from public.groups as event;

insert into public.conversation_members (conversation_id, user_id)
select conversation.id, member.user_id
from public.group_members as member
join public.conversations as conversation
  on conversation.group_id = member.group_id
where member.status = 'accepted';

-- Reading -------------------------------------------------------------------------

-- Whether the signed-in user, a member of the conversation conversation_id,
-- reads a message of sender_id sent at sent_at: always in a private
-- conversation; in the chat of an event, when sent since they arrived and
-- not by a suspended member.
create function private.can_read_message(
  conversation_id uuid,
  sender_id uuid,
  sent_at timestamptz
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.conversations as conversation
    join public.conversation_members as member
      on member.conversation_id = conversation.id
      and member.user_id = (select auth.uid())
    where conversation.id = can_read_message.conversation_id
      and (
        conversation.kind = 'private'
        or (
          member.joined_at <= sent_at
          and not private.is_suspended(sender_id)
        )
      )
  );
$$;

revoke all on function private.can_read_message(uuid, uuid, timestamptz)
  from public;
grant execute on function private.can_read_message(uuid, uuid, timestamptz)
  to authenticated;

-- As in create_reports, with the rules of the chat of an event. Realtime
-- applies it too: a message sent before the user arrived never reaches them.
drop policy "Members can read the messages of their conversations"
  on public.messages;

create policy "Members can read the messages of their conversations"
  on public.messages for select
  to authenticated
  using (
    private.can_read_conversation(conversation_id)
    and private.can_read_message(conversation_id, sender_id, created_at)
    and not private.reported_by_me('message', id)
  );

-- The list of conversations ------------------------------------------------------

-- As in create_messaging, with the chats of the user's events: kind,
-- group_id and group_title as last columns, the person columns null for an
-- event. Apps that do not know them skip a row without a person. In the
-- chat of an event, the last message and the unread count follow the
-- rules above, and a chat without messages counts from the user's arrival.
drop function public.my_conversations();

create function public.my_conversations()
returns table (
  conversation_id uuid,
  user_id uuid,
  display_name text,
  avatar_path text,
  can_write boolean,
  last_message_body text,
  last_message_is_mine boolean,
  last_message_at timestamptz,
  unread_count integer,
  kind text,
  group_id uuid,
  group_title text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    conversation.id,
    person.id,
    person.display_name,
    person.avatar_path,
    conversation.kind = 'group'
      or private.are_friends(conversation.user_a, conversation.user_b),
    last_message.body,
    last_message.sender_id = (select auth.uid()),
    coalesce(
      last_message.created_at,
      case when conversation.kind = 'group' then member.joined_at
        else conversation.created_at end
    ),
    (
      select count(*)::integer
      from public.messages as unread
      where unread.conversation_id = conversation.id
        and unread.sender_id <> (select auth.uid())
        and unread.deleted_at is null
        and unread.created_at > member.last_read_at
        and private.can_read_message(unread.conversation_id,
          unread.sender_id, unread.created_at)
    ),
    conversation.kind,
    conversation.group_id,
    event.title
  from public.conversation_members as member
  join public.conversations as conversation
    on conversation.id = member.conversation_id
  left join public.groups as event on event.id = conversation.group_id
  left join lateral public.get_public_profile(
    case
      when conversation.kind <> 'private' then null
      when conversation.user_a = (select auth.uid()) then conversation.user_b
      else conversation.user_a
    end
  ) as person on true
  left join lateral (
    select message.body, message.sender_id, message.created_at
    from public.messages as message
    where message.conversation_id = conversation.id
      and private.can_read_message(message.conversation_id,
        message.sender_id, message.created_at)
    order by message.created_at desc
    limit 1
  ) as last_message on true
  where member.user_id = (select auth.uid())
    and (conversation.kind = 'group' or person.id is not null)
  order by 8 desc;
$$;

revoke all on function public.my_conversations() from public, anon;
grant execute on function public.my_conversations() to authenticated;

-- The event, with its chat ----------------------------------------------------------

-- As in add_event_participation, with the conversation of the event for its
-- accepted members (null otherwise), as a last column.
drop function public.event_details(uuid);

create function public.event_details(event_id uuid)
returns table (
  id uuid,
  title text,
  description text,
  category public.event_category,
  join_mode public.group_join_mode,
  max_participants integer,
  participant_count integer,
  latitude double precision,
  longitude double precision,
  is_exact_place boolean,
  starts_at timestamptz,
  ends_at timestamptz,
  visible_until timestamptz,
  organizer_id uuid,
  organizer_name text,
  organizer_avatar_path text,
  my_role public.group_role,
  my_status public.group_member_status,
  has_blocked_participant boolean,
  conversation_id uuid
)
language sql
stable
security definer
set search_path = ''
as $$
  select event.id, event.title, event.description, event.category,
    event.join_mode, event.max_participants, event.participant_count,
    event.latitude, event.longitude, event.is_exact_place, event.starts_at,
    event.ends_at, event.visible_until, event.organizer_id,
    event.organizer_name, event.organizer_avatar_path, event.my_role,
    event.my_status, event.has_blocked_participant, conversation.id
  from private.visible_events() as event
  left join public.conversations as conversation
    on conversation.group_id = event.id
    and event.my_status = 'accepted'
  where event.id = event_details.event_id;
$$;

revoke all on function public.event_details(uuid) from public, anon;
grant execute on function public.event_details(uuid) to authenticated;
