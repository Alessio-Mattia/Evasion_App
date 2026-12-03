-- Reports of events, and two follow-ups of reports:
-- - anyone who sees an event can report it, except its organizer; the
--   organizer is the reported person, and is not told;
-- - a reported event disappears for the person who reported it, unless they
--   take part in it (they keep its place and its chat);
-- - an event reported by 3 different people (BusinessRules
--   .eventReportsBeforeHidden) leaves the map for everyone but its members,
--   pending a review (groups.hidden_at): nobody can join it any more, and
--   its organizer can no longer accept requests;
-- - a message of an event chat sent before the user arrived can no longer
--   be reported: they cannot read it;
-- - a person the user blocked can still be reported: blocking first is
--   the natural reflex, and the report must stay possible after it.

-- Set when an event is hidden for everyone but its members pending a
-- review. Not readable nor writable from the app (no grant on groups):
-- reviewers clear it in Studio to show the event again, or delete it.
alter table public.groups add column hidden_at timestamptz;

-- Reporting -------------------------------------------------------------------

-- As in moderation_follow_ups, with events, messages read only since the
-- user's arrival, and the people the user blocked.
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

  -- Reported by 3 different people: hidden for everyone pending a review
  -- (BusinessRules.postReportsBeforeHidden, .eventReportsBeforeHidden).
  if target_type in ('post', 'group') and (
    select count(*) from public.reports as report
    where report.target_type = target_type
      and report.target_id = target_id
      and report.reporter_id is not null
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

-- Visibility ------------------------------------------------------------------

-- As in moderation_follow_ups, and an event hidden pending a review, or
-- reported by the user, is shown only to its accepted members: they keep
-- its place and its chat until a review.
create or replace function private.visible_events()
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
  display_geog extensions.geography
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    event.id,
    event.title,
    event.description,
    event.category,
    event.join_mode,
    event.max_participants,
    private.event_participants(event.id),
    extensions.st_y(place.geog::extensions.geometry),
    extensions.st_x(place.geog::extensions.geometry),
    coalesce(mine.status = 'accepted', false),
    event.starts_at,
    event.ends_at,
    event.visible_until,
    event.organizer_id,
    organizer.display_name,
    organizer.avatar_path,
    mine.role,
    mine.status,
    exists (
      select 1
      from public.group_members as member
      join public.blocks as block
        on block.blocked_id = member.user_id
        and block.blocker_id = (select auth.uid())
      where member.group_id = event.id and member.status = 'accepted'
    ),
    event.display_geog
  from public.groups as event
  join public.profiles as organizer on organizer.id = event.organizer_id
  left join public.group_members as mine
    on mine.group_id = event.id and mine.user_id = (select auth.uid())
  cross join lateral (
    select case when mine.status = 'accepted'
      then event.exact_geog else event.display_geog end as geog
  ) as place
  where event.kind = 'event'
    and (
      event.organizer_id = (select auth.uid())
      or private.can_view_profile(event.organizer_id)
      -- An event the user is in stays theirs, even handed over to someone
      -- blocked: inside an event, blocks do not apply.
      or mine.status is not null
    )
    and (event.visible_until > now() or mine.status = 'accepted')
    and not exists (
      select 1 from public.group_exclusions as excluded
      where excluded.group_id = event.id
        and excluded.user_id = (select auth.uid())
    )
    and (
      mine.status = 'accepted'
      or (
        event.hidden_at is null
        and not private.reported_by_me('group', event.id)
      )
    );
$$;

-- Joining ---------------------------------------------------------------------

-- As in add_event_participation, and an event hidden pending a review, or
-- reported by the user, cannot be joined: as if it could not be seen.
create or replace function public.join_event(event_id uuid)
returns public.group_member_status
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  event public.groups;
  current_status public.group_member_status;
begin
  if not exists (
    select 1 from public.profiles where id = me and is_complete
  ) then
    raise exception 'the profile must be complete to join'
      using errcode = 'insufficient_privilege';
  end if;

  select * into event from public.groups as existing
  where existing.id = event_id
    and existing.visible_until > now()
    and (
      existing.organizer_id = me
      or private.can_view_profile(existing.organizer_id)
      -- An event handed over to someone blocked stays the user's.
      or exists (
        select 1 from public.group_members as member
        where member.group_id = existing.id and member.user_id = me
      )
    )
    and not exists (
      select 1 from public.group_exclusions as excluded
      where excluded.group_id = existing.id and excluded.user_id = me
    )
    and (
      (
        existing.hidden_at is null
        and not private.reported_by_me('group', existing.id)
      )
      -- Joining again changes nothing for someone already in it.
      or exists (
        select 1 from public.group_members as member
        where member.group_id = existing.id and member.user_id = me
      )
    )
  for update;
  if event.id is null then
    raise exception 'no such event'
      using errcode = 'no_data_found';
  end if;

  select member.status into current_status
  from public.group_members as member
  where member.group_id = event_id and member.user_id = me;
  if current_status is not null then
    return current_status;
  end if;

  if event.join_mode = 'on_request' then
    insert into public.group_members (group_id, user_id, status)
    values (event_id, me, 'pending');
    -- Asking, withdrawing and asking again tells the organizer only once
    -- until they read it.
    if not exists (
      select 1 from public.notifications as told
      where told.user_id = event.organizer_id
        and told.kind = 'event_request'
        and told.other_user_id = me
        and told.group_id = event_id
        and told.read_at is null
    ) then
      insert into public.notifications (user_id, kind, other_user_id,
        group_id, group_title)
      values (event.organizer_id, 'event_request', me, event_id,
        event.title);
    end if;
    return 'pending';
  end if;

  -- BusinessRules.eventParticipantsMax, organizer included.
  if event.max_participants is not null
    and private.event_participants(event_id) >= event.max_participants
  then
    raise exception 'the event is full'
      using errcode = 'program_limit_exceeded';
  end if;

  insert into public.group_members (group_id, user_id)
  values (event_id, me);
  perform private.notify_blockers_of_newcomer(event, me, me);
  return 'accepted';
end;
$$;

-- As in add_event_participation, and nobody new comes into an event hidden
-- pending a review: its requests can no longer be accepted.
create or replace function public.accept_request(event_id uuid, user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups := private.my_event(event_id);
  asked_at timestamptz;
begin
  if event.hidden_at is not null then
    raise exception 'the event is hidden pending a review'
      using errcode = 'no_data_found';
  end if;

  select member.joined_at into asked_at
  from public.group_members as member
  where member.group_id = event_id
    and member.user_id = user_id
    and member.status = 'pending';
  if asked_at is null then
    raise exception 'no such request'
      using errcode = 'no_data_found';
  end if;

  if event.max_participants is not null
    and private.event_participants(event_id) >= event.max_participants
  then
    raise exception 'the event is full'
      using errcode = 'program_limit_exceeded';
  end if;

  -- The arrival counts from now, for the history of the group chat.
  update public.group_members as member
  set status = 'accepted', joined_at = now()
  where member.group_id = event_id and member.user_id = user_id;

  insert into public.notifications (user_id, kind, other_user_id, group_id,
    group_title)
  values (user_id, 'event_accepted', event.organizer_id, event_id,
    event.title);

  perform private.notify_blockers_of_newcomer(event, user_id,
    event.organizer_id);

  if exists (
    select 1
    from public.group_members as member
    join public.blocks as block
      on block.blocked_id = member.user_id and block.blocker_id = user_id
    where member.group_id = event_id
      and member.status = 'accepted'
      and member.joined_at > asked_at
      and member.user_id <> user_id
  ) then
    insert into public.notifications (user_id, kind, group_id, group_title)
    values (user_id, 'event_blocked_member_joined', event_id, event.title);
  end if;
end;
$$;
