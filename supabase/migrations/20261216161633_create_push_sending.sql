-- Push notifications, part B: who receives which push, and the call to the
-- send-push Edge Function, which writes the texts and sends them through
-- FCM.
--
-- Rules (validated, provisional):
-- - pushed: new messages; match; event_request, event_accepted,
--   event_changed, event_cancelled, event_handed_over; group_invited,
--   group_handed_over. Other notifications stay in the app only, and likes
--   are never told;
-- - each category can be turned off (create_push_tokens, wants_push);
-- - nobody suspended receives a push, and a notification never names someone
--   the user cannot see;
-- - in a group or an event, no push for a message of someone the user
--   blocked (the app folds them), but one for a message of someone who
--   blocked the user: blocks do not apply inside a group, so they read that
--   message and its sender in the chat anyway, and pushes missing from one
--   member only would tell them who blocked them;
-- - a conversation pushes at most once a minute to a member who has not
--   read since its last push (BusinessRules.pushMessageCooldown); the phone
--   also replaces the previous push of a conversation by the new one.
--
-- The selection lives here, tested in SQL; send-push only sends. It is
-- called right after the insert commits (pg_net), with the project's secret
-- key from Vault, like purge-expired-posts: without it, as in local tests,
-- nothing is sent.

-- When a member was last pushed about a conversation --------------------------

alter table public.conversation_members
  add column last_pushed_at timestamptz;

-- Categories -------------------------------------------------------------------

-- The push category of a notification kind, or null for one never pushed.
create function private.push_category(kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when kind = 'match' then 'matches'
    when kind in ('event_request', 'event_accepted', 'event_changed',
      'event_cancelled', 'event_handed_over') then 'events'
    when kind in ('group_invited', 'group_handed_over') then 'groups'
  end;
$$;

-- Whether viewer may be shown target's name: both complete, neither blocked
-- by the other, target not suspended. As can_view_profile, for a user who is
-- not the one signed in.
create function private.can_be_named_to(viewer uuid, target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
      select 1 from public.profiles
      where id = target and is_complete
    )
    and not private.is_blocked(viewer, target)
    and not private.is_suspended(target);
$$;

revoke all on function private.can_be_named_to(uuid, uuid) from public;

-- What send-push sends -------------------------------------------------------

-- The devices to tell about notification_id, with what to say: its kind,
-- the other person's name when the user may see it (null otherwise), and
-- the group or event. Nothing for a kind never pushed, a category turned
-- off, a suspended user, or a notification already read.
create function public.push_for_notification(notification_id uuid)
returns table (
  token text,
  platform text,
  kind text,
  other_user_id uuid,
  other_name text,
  group_id uuid,
  group_title text
)
language sql
stable
security definer
set search_path = ''
as $$
  select device.token, device.platform, notification.kind,
    person.id, person.display_name,
    notification.group_id, notification.group_title
  from public.notifications as notification
  join public.push_tokens as device on device.user_id = notification.user_id
  left join public.profiles as person
    on person.id = notification.other_user_id
    and private.can_be_named_to(notification.user_id, person.id)
  where notification.id = push_for_notification.notification_id
    and notification.read_at is null
    and private.push_category(notification.kind) is not null
    and private.wants_push(notification.user_id,
      private.push_category(notification.kind))
    and not private.is_suspended(notification.user_id)
    -- A match is only about someone: never pushed without them.
    and (notification.kind <> 'match' or person.id is not null);
$$;

-- The devices to tell about message_id, with what to say, and records the
-- push for the cooldown. For every member but the sender who reads it, is
-- not suspended, wants messages, did not block the sender (being blocked by
-- them changes nothing, see above), and was not pushed about the
-- conversation in the last minute without reading since
-- (BusinessRules.pushMessageCooldown).
create function public.push_for_message(message_id uuid)
returns table (
  token text,
  platform text,
  conversation_id uuid,
  conversation_kind text,
  sender_name text,
  group_id uuid,
  group_title text,
  group_kind text,
  body text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  message public.messages;
  recipients uuid[];
begin
  select * into message from public.messages as sent
  where sent.id = push_for_message.message_id and sent.body is not null;
  if message.id is null or private.is_suspended(message.sender_id) then
    return;
  end if;

  select coalesce(array_agg(member.user_id), '{}') into recipients
  from public.conversation_members as member
  where member.conversation_id = message.conversation_id
    and member.user_id <> message.sender_id
    and member.joined_at <= message.created_at
    and not private.is_suspended(member.user_id)
    and private.wants_push(member.user_id, 'messages')
    and not exists (
      select 1 from public.blocks as block
      where block.blocker_id = member.user_id
        and block.blocked_id = message.sender_id
    )
    and (
      member.last_pushed_at is null
      or member.last_read_at >= member.last_pushed_at
      or member.last_pushed_at <= now() - interval '1 minute'
    );

  update public.conversation_members as member
  set last_pushed_at = now()
  where member.conversation_id = message.conversation_id
    and member.user_id = any (recipients);

  return query
  select device.token, device.platform, conversation.id, conversation.kind,
    sender.display_name, target.id, target.title, target.kind::text,
    message.body
  from public.conversations as conversation
  join public.push_tokens as device on device.user_id = any (recipients)
  join public.profiles as sender on sender.id = message.sender_id
  left join public.groups as target on target.id = conversation.group_id
  where conversation.id = message.conversation_id;
end;
$$;

-- Forgets the devices FCM no longer knows: the app was uninstalled, or the
-- token renewed.
create function public.forget_push_tokens(tokens text[])
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_tokens where token = any (tokens);
$$;

-- Only send-push, with the secret key, calls them.
revoke all on function public.push_for_notification(uuid)
  from public, anon, authenticated;
revoke all on function public.push_for_message(uuid)
  from public, anon, authenticated;
revoke all on function public.forget_push_tokens(text[])
  from public, anon, authenticated;

grant execute on function public.push_for_notification(uuid)
  to service_role;
grant execute on function public.push_for_message(uuid) to service_role;
grant execute on function public.forget_push_tokens(text[])
  to service_role;

-- Calling send-push --------------------------------------------------------------

-- Asks send-push to send the push of what (a notification or a message,
-- see the function), once the transaction commits. Skipped without the
-- project's URL and secret key in Vault, as in local tests.
create function private.request_push(what jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  project_url text;
  secret_key text;
begin
  select decrypted_secret into project_url
  from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into secret_key
  from vault.decrypted_secrets where name = 'secret_key';
  if project_url is null or secret_key is null then
    return;
  end if;

  perform net.http_post(
    url := project_url || '/functions/v1/send-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', secret_key
    ),
    body := what,
    timeout_milliseconds := 10000
  );
end;
$$;

revoke all on function private.request_push(jsonb) from public;

-- Whether anyone could be pushed about new: a kind pushed and a device, so
-- that most inserts call nothing.
create function private.request_notification_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.push_category(new.kind) is not null
    and exists (
      select 1 from public.push_tokens where user_id = new.user_id
    )
  then
    perform private.request_push(
      jsonb_build_object('notification_id', new.id));
  end if;
  return null;
end;
$$;

create function private.request_message_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1
    from public.conversation_members as member
    join public.push_tokens as device on device.user_id = member.user_id
    where member.conversation_id = new.conversation_id
      and member.user_id <> new.sender_id
  ) then
    perform private.request_push(jsonb_build_object('message_id', new.id));
  end if;
  return null;
end;
$$;

revoke all on function private.request_notification_push() from public;
revoke all on function private.request_message_push() from public;

create trigger on_notification_request_push
  after insert on public.notifications
  for each row
  execute function private.request_notification_push();

create trigger on_message_request_push
  after insert on public.messages
  for each row
  execute function private.request_message_push();
