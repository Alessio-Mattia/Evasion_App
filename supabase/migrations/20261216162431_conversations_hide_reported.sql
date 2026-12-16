-- The list of conversations leaves out the messages the user reported, as
-- the conversation itself does (the read policy of messages): their text no
-- longer shows as the preview, and they no longer count as unread. The
-- preview is then the message before, or nothing when none is left. The
-- others in the conversation see no difference.

-- As in conversation_sender_and_invite_dedupe, with the two filters on
-- private.reported_by_me.
create or replace function public.my_conversations()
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
        and not private.reported_by_me('message', unread.id)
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
      and not private.reported_by_me('message', message.id)
    order by message.created_at desc
    limit 1
  ) as last_message on true
  where member.user_id = (select auth.uid())
    and (conversation.kind = 'group' or person.id is not null)
  order by 8 desc;
$$;
