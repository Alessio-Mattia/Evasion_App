-- After the review of a reported post, as for events (add_event_review):
-- the reviewers either take it down or open it again, in Studio:
--
--   select private.take_down_post('<post id>', 'discrimination');
--   select private.reopen_post('<post id>');
--
-- Rules (validated):
-- - nobody is told when a post is hidden pending a review, nor when it is
--   opened again: its author never knows;
-- - a post taken down is deleted, and its author is told why. Whoever saw
--   or pinned it is told nothing: it disappears, as when it expires.

-- Notifications ---------------------------------------------------------------

alter table public.notifications
  -- When the post taken down was published, to tell the author which one:
  -- it is deleted, and may have had no caption.
  add column post_created_at timestamptz,
  drop constraint notifications_kind_check,
  add constraint notifications_kind_check
  check (kind in (
    'match', 'match_cancelled',
    -- To the organizer; other_user_id asked to join.
    'event_request',
    -- From the organizer (other_user_id) to a member or a requester.
    'event_accepted', 'event_changed', 'event_cancelled', 'event_removed',
    -- Without other_user_id: to a member, someone they blocked became a
    -- member too (who, they see in the member list); to the member who
    -- now organizes an event, its organizer having left; to the organizer,
    -- their event was taken down after a review, for reason.
    'event_blocked_member_joined', 'event_handed_over', 'event_taken_down',
    -- From the admin of a private group (other_user_id): invited to it,
    -- removed from it.
    'group_invited', 'group_removed',
    -- Without other_user_id: as for events.
    'group_blocked_member_joined', 'group_handed_over',
    -- Without other_user_id: to its author, a post was taken down after a
    -- review, for reason.
    'post_taken_down'
  )),
  drop constraint notifications_other_user,
  add constraint notifications_other_user
  check (
    (other_user_id is null)
    = (kind in ('event_blocked_member_joined', 'event_handed_over',
      'event_taken_down', 'group_blocked_member_joined',
      'group_handed_over', 'post_taken_down'))
  ),
  drop constraint notifications_reason,
  add constraint notifications_reason
  check (
    (reason is not null) = (kind in ('event_taken_down', 'post_taken_down'))
  ),
  add constraint notifications_post
  check ((post_created_at is not null) = (kind = 'post_taken_down'));

-- As in add_event_review, with the posts taken down.
drop function public.my_notifications();

create function public.my_notifications()
returns table (
  id uuid,
  kind text,
  user_id uuid,
  display_name text,
  avatar_path text,
  created_at timestamptz,
  read_at timestamptz,
  group_id uuid,
  group_title text,
  reason public.removal_reason,
  post_created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    notification.id,
    notification.kind,
    person.id,
    person.display_name,
    person.avatar_path,
    notification.created_at,
    notification.read_at,
    notification.group_id,
    notification.group_title,
    notification.reason,
    notification.post_created_at
  from public.notifications as notification
  left join lateral public.get_public_profile(
    notification.other_user_id
  ) as person on true
  where notification.user_id = (select auth.uid())
    and (
      person.id is not null
      or notification.kind like 'event\_%'
      or notification.kind like 'group\_%'
      or notification.kind = 'post_taken_down'
    )
  order by notification.created_at desc
  limit 100;
$$;

revoke all on function public.my_notifications() from public, anon;
grant execute on function public.my_notifications() to authenticated;

-- As in add_event_review, and a post taken down is pushed. No setting turns
-- 'moderation' off (valid_notification_prefs), so it always is.
create or replace function private.push_category(kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when kind = 'match' then 'matches'
    when kind in ('event_request', 'event_accepted', 'event_changed',
      'event_cancelled', 'event_handed_over', 'event_taken_down') then 'events'
    when kind in ('group_invited', 'group_handed_over') then 'groups'
    when kind = 'post_taken_down' then 'moderation'
  end;
$$;

-- Reviewing -------------------------------------------------------------------

-- Takes a post down, for good: its author is told why, and its reports are
-- marked as actioned. Its photo goes with the next cleanup
-- (purge-expired-posts). Fails with no_data_found for an unknown post: it
-- may have expired, or its author deleted it.
create function private.take_down_post(
  post_id uuid,
  reason public.removal_reason
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  post public.posts;
begin
  delete from public.posts as gone where gone.id = post_id
  returning * into post;
  if post.id is null then
    raise exception 'no such post: expired, or already deleted'
      using errcode = 'no_data_found';
  end if;

  insert into public.notifications (user_id, kind, reason, post_created_at)
  values (post.author_id, 'post_taken_down', reason, post.created_at);

  update public.reports as report
  set status = 'actioned', reviewed_at = now()
  where report.target_type = 'post'
    and report.target_id = post_id
    and report.status = 'open';
end;
$$;

-- Opens a post hidden pending a review again, and dismisses its reports.
-- Nobody is told. Whoever reported it still does not see it. Fails with
-- no_data_found for an unknown post.
create function private.reopen_post(post_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
begin
  update public.posts as post
  set hidden_at = null
  where post.id = post_id;
  if not found then
    raise exception 'no such post: expired, or already deleted'
      using errcode = 'no_data_found';
  end if;

  update public.reports as report
  set status = 'dismissed', reviewed_at = now()
  where report.target_type = 'post'
    and report.target_id = post_id
    and report.status = 'open';
end;
$$;

-- For the reviewers in Studio, never from the app.
revoke all on function private.take_down_post(uuid, public.removal_reason)
  from public;
revoke all on function private.reopen_post(uuid) from public;
