-- Two follow-ups to private groups:
-- - the list of conversations tells who wrote the last message, so a group
--   or an event can show "Léa : …" in its preview;
-- - inviting someone again to a group does not tell them again while they
--   have not read the previous invitation, as event_request in join_event.

-- The list of conversations ------------------------------------------------------

-- As in create_private_groups, with two last columns:
-- - last_message_sender_id: who wrote the last message the user can read,
--   null without one;
-- - last_message_sender_name: their name, only in the chat of a group or an
--   event, and only while they are an accepted member of it with a complete
--   profile and not suspended: the rules of group_members and
--   event_members, so a person the user blocked keeps their name there. Null
--   otherwise (a private conversation already has display_name; a former
--   member shows as such in the app). Kept for a deleted message.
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
  group_title text,
  group_kind text,
  last_message_sender_id uuid,
  last_message_sender_name text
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
    target.title,
    target.kind::text,
    last_message.sender_id,
    (
      select profile.display_name
      from public.group_members as sender
      join public.profiles as profile on profile.id = sender.user_id
      where conversation.kind = 'group'
        and sender.group_id = conversation.group_id
        and sender.user_id = last_message.sender_id
        and sender.status = 'accepted'
        and profile.is_complete
        and not private.is_suspended(sender.user_id)
    )
  from public.conversation_members as member
  join public.conversations as conversation
    on conversation.id = member.conversation_id
  left join public.groups as target on target.id = conversation.group_id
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

-- Inviting -----------------------------------------------------------------------

-- As in create_private_groups, but someone invited again to the same group
-- (after declining, or after the admin withdrew the invitation) is told only
-- once until they read it, whoever invites them, a new admin included.
create or replace function private.invite_friends(target public.groups,
  friend_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  invited uuid[];
begin
  select coalesce(array_agg(distinct friend), '{}') into invited
  from unnest(coalesce(friend_ids, '{}')) as friend
  where friend is not null
    and friend <> me
    and not exists (
      select 1 from public.group_members as member
      where member.group_id = target.id and member.user_id = friend
    );

  if exists (
    select 1 from unnest(invited) as friend
    where not private.are_friends(me, friend)
  ) then
    raise exception 'only friends can be invited'
      using errcode = 'insufficient_privilege';
  end if;

  if (
    select count(*) from public.group_members as member
    where member.group_id = target.id
  ) + cardinality(invited) > 50 then
    raise exception 'a group has at most 50 members'
      using errcode = 'program_limit_exceeded';
  end if;

  insert into public.group_members (group_id, user_id, status)
  select target.id, friend, 'pending' from unnest(invited) as friend;

  insert into public.notifications (user_id, kind, other_user_id, group_id,
    group_title)
  select friend, 'group_invited', me, target.id, target.title
  from unnest(invited) as friend
  where not exists (
    select 1 from public.notifications as told
    where told.user_id = friend
      and told.kind = 'group_invited'
      and told.group_id = target.id
      and told.read_at is null
  );
end;
$$;

revoke all on function private.invite_friends(public.groups, uuid[])
  from public;
