-- After the review of a reported event, the reviewers either take it down
-- or open it again, in Studio:
--
--   select private.take_down_event('<event id>', 'discrimination');
--   select private.reopen_event('<event id>');
--
-- Rules (validated):
-- - while an event is hidden pending a review, nobody is told, and its
--   organizer does not see its requests: they could not accept them, and
--   would guess why;
-- - an event taken down is deleted. Its organizer is told why; the others
--   are only told that it is cancelled, never why;
-- - an event opened again comes back as it was, and nobody is ever told;
-- - reports already reviewed no longer count towards hiding: a single new
--   report would hide an event or a post just opened again.

-- Why an event was taken down, as told to its organizer. 'rules' is for
-- anything else against the rules of the app.
create type public.removal_reason as enum (
  'inappropriate', 'discrimination', 'harassment', 'dangerous', 'spam',
  'rules'
);

-- Notifications ---------------------------------------------------------------

alter table public.notifications
  add column reason public.removal_reason,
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
    'group_blocked_member_joined', 'group_handed_over'
  )),
  drop constraint notifications_other_user,
  add constraint notifications_other_user
  check (
    (other_user_id is null)
    = (kind in ('event_blocked_member_joined', 'event_handed_over',
      'event_taken_down', 'group_blocked_member_joined',
      'group_handed_over'))
  ),
  add constraint notifications_reason
  check ((reason is not null) = (kind = 'event_taken_down'));

-- As in create_private_groups, with the reason of an event taken down.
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
  reason public.removal_reason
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
    notification.reason
  from public.notifications as notification
  left join lateral public.get_public_profile(
    notification.other_user_id
  ) as person on true
  where notification.user_id = (select auth.uid())
    and (
      person.id is not null
      or notification.kind like 'event\_%'
      or notification.kind like 'group\_%'
    )
  order by notification.created_at desc
  limit 100;
$$;

revoke all on function public.my_notifications() from public, anon;
grant execute on function public.my_notifications() to authenticated;

-- As in create_push_sending, and an event taken down is pushed, as the
-- others about events. The push does not give the reason (send-push): a
-- lock screen can be read by others.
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
  end;
$$;

-- Hidden events ---------------------------------------------------------------

-- As in create_private_groups, and the requests of an event hidden pending
-- a review are not shown to its organizer. They come back with it.
create or replace function public.event_members(event_id uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_path text,
  role public.group_role,
  status public.group_member_status,
  joined_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select member.user_id, profile.display_name, profile.avatar_path,
    member.role, member.status, member.joined_at
  from public.group_members as member
  join public.profiles as profile on profile.id = member.user_id
  join public.groups as event
    on event.id = member.group_id and event.kind = 'event'
  join public.group_members as mine
    on mine.group_id = member.group_id
    and mine.user_id = (select auth.uid())
    and mine.status = 'accepted'
  where member.group_id = event_members.event_id
    and profile.is_complete
    and not private.is_suspended(member.user_id)
    and (
      member.status = 'accepted'
      or (mine.role = 'organizer' and event.hidden_at is null)
    )
  order by member.role = 'organizer' desc, member.status, member.joined_at;
$$;

-- As in add_event_reports, counting only the reports still to review
-- before hiding a post or an event.
create or replace function public.report_content(
  target_type public.report_target,
  target_id uuid,
  reason public.report_reason,
  details text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  kept_details text := nullif(private.trim_text(details), '');
  reported uuid;
  copy jsonb;
begin
  if not exists (
    select 1 from public.profiles where id = me and is_complete
  ) then
    raise exception 'the profile must be complete to report'
      using errcode = 'insufficient_privilege';
  end if;

  if kept_details is not null and char_length(kept_details) > 500 then
    raise exception 'report details have at most 500 characters'
      using errcode = 'check_violation';
  end if;

  -- Already reported: it is hidden for the user, and nothing changes.
  if exists (
    select 1 from public.reports as report
    where report.reporter_id = me
      and report.target_type = target_type
      and report.target_id = target_id
  ) then
    return;
  end if;

  if (
    select count(*) from public.reports as report
    where report.reporter_id = me
      and report.created_at > now() - interval '24 hours'
  ) >= 20 then
    raise exception 'too many reports today'
      using errcode = 'program_limit_exceeded';
  end if;

  case target_type
    when 'profile' then
      if target_id <> me and (
        private.can_view_profile(target_id)
        -- Someone the user blocked: no longer visible, still reportable.
        or exists (
          select 1
          from public.blocks as block
          join public.profiles as blocked
            on blocked.id = block.blocked_id and blocked.is_complete
          where block.blocker_id = me and block.blocked_id = target_id
        )
      ) then
        select profile.id, jsonb_build_object(
            'display_name', profile.display_name,
            'avatar_path', profile.avatar_path,
            'bio', profile.bio,
            'occupation', profile.occupation,
            'university', profile.university
          )
          into reported, copy
        from public.profiles as profile
        where profile.id = target_id;
      elsif target_id = me then
        reported := me;
      end if;
    when 'post' then
      select post.author_id, jsonb_build_object(
          'caption', post.caption,
          'image_path', post.image_path,
          'audience', post.audience,
          'created_at', post.created_at
        )
        into reported, copy
      from public.posts as post
      where post.id = target_id
        and post.expires_at > now()
        and private.can_view_post(post.author_id, post.id, post.audience);
    when 'message' then
      select message.sender_id, jsonb_build_object(
          'body', message.body,
          'conversation_id', message.conversation_id,
          'sent_at', message.created_at
        )
        into reported, copy
      from public.messages as message
      where message.id = target_id
        and message.deleted_at is null
        and private.can_read_conversation(message.conversation_id)
        and private.can_read_message(message.conversation_id,
          message.sender_id, message.created_at);
    when 'group' then
      -- The exact place is kept, even for someone who only saw the zone:
      -- the reviewers need to know where it happens.
      select event.organizer_id, jsonb_build_object(
          'title', event.title,
          'description', event.description,
          'category', event.category,
          'join_mode', event.join_mode,
          'starts_at', event.starts_at,
          'ends_at', event.ends_at,
          'organizer_id', event.organizer_id,
          'latitude', extensions.st_y(event.exact_geog::extensions.geometry),
          'longitude', extensions.st_x(event.exact_geog::extensions.geometry)
        )
        into reported, copy
      from public.groups as event
      where event.id = target_id
        and exists (
          select 1 from private.visible_events() as visible
          where visible.id = event.id
        );
  end case;

  if reported is null then
    raise exception 'nothing to report'
      using errcode = 'no_data_found';
  end if;
  if reported = me then
    raise exception 'a user cannot report themselves'
      using errcode = 'check_violation';
  end if;

  insert into public.reports (reporter_id, reported_user_id, target_type,
    target_id, reason, details, content)
  values (me, reported, target_type, target_id, reason, kept_details, copy)
  on conflict do nothing;

  -- Reported by 3 different people since the last review: hidden for everyone pending a review
  -- (BusinessRules.postReportsBeforeHidden, .eventReportsBeforeHidden).
  if target_type in ('post', 'group') and (
    select count(*) from public.reports as report
    where report.target_type = target_type
      and report.target_id = target_id
      and report.reporter_id is not null
      and report.status = 'open'
  ) >= 3 then
    if target_type = 'post' then
      update public.posts
      set hidden_at = now()
      where id = target_id and hidden_at is null;
    else
      update public.groups
      set hidden_at = now()
      where id = target_id and hidden_at is null;
    end if;
  end if;
end;
$$;

-- Reviewing -------------------------------------------------------------------

-- Takes an event down, for good: its organizer is told why, the others only
-- that it is cancelled, unless it is already over. Its reports are marked as
-- actioned. Fails with no_data_found for an unknown event.
create function private.take_down_event(
  event_id uuid,
  reason public.removal_reason
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups;
begin
  select * into event from public.groups as existing
  where existing.id = event_id and existing.kind = 'event'
  for update;
  if event.id is null then
    raise exception 'no such event'
      using errcode = 'no_data_found';
  end if;

  if event.visible_until > now() then
    perform private.notify_event_members(event, 'event_cancelled', true);
  end if;
  insert into public.notifications (user_id, kind, group_title, reason)
  values (event.organizer_id, 'event_taken_down', event.title, reason);

  update public.reports as report
  set status = 'actioned', reviewed_at = now()
  where report.target_type = 'group'
    and report.target_id = event_id
    and report.status = 'open';

  delete from public.groups as gone where gone.id = event_id;
end;
$$;

-- Opens an event hidden pending a review again, and dismisses its reports.
-- Nobody is told. Whoever reported it still does not see it. Fails with
-- no_data_found for an unknown event.
create function private.reopen_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
begin
  update public.groups as event
  set hidden_at = null
  where event.id = event_id and event.kind = 'event';
  if not found then
    raise exception 'no such event'
      using errcode = 'no_data_found';
  end if;

  update public.reports as report
  set status = 'dismissed', reviewed_at = now()
  where report.target_type = 'group'
    and report.target_id = event_id
    and report.status = 'open';
end;
$$;

-- For the reviewers in Studio, never from the app.
revoke all on function private.take_down_event(uuid, public.removal_reason)
  from public;
revoke all on function private.reopen_event(uuid) from public;
