-- Follow-ups of the reviews of #73, #76, #77 and #79:
-- - a suspended account can no longer write nor read messages, and their
--   private conversations are closed for their friends too;
-- - suspended members no longer show in the member list of an event;
-- - someone removed from an event, or refused, no longer sees it;
-- - a text made only of blanks (line breaks, tabs...) is refused everywhere,
--   as in the app: btrim() only removed spaces.

-- Blanks ------------------------------------------------------------------------

-- value without the blanks at both ends: the same ones as Dart's
-- String.trim(), so that the server and the app agree on an empty text.
create function private.trim_text(value text)
returns text
language sql
immutable
strict
parallel safe
set search_path = ''
as $$
  select btrim(value,
    E' \t\n\u000b\f\r\u0085       '
    || E'          '
    || E'　﻿');
$$;

revoke all on function private.trim_text(text) from public;
-- Profiles and their pages are written by the app itself: their checks
-- call it as the user.
grant execute on function private.trim_text(text) to authenticated;

-- The checks of the tables, as before with the blanks of trim_text.

alter table public.profiles
  drop constraint profiles_display_name_check,
  add constraint profiles_display_name_check
    check (private.trim_text(display_name) <> '');

alter table public.profile_pages
  drop constraint profile_pages_caption_not_blank,
  add constraint profile_pages_caption_not_blank
    check (
      content -> 'caption' is null
      or private.trim_text(content ->> 'caption') <> ''
    ),
  drop constraint profile_pages_content_matches_type,
  add constraint profile_pages_content_matches_type check (
    (
      type = 'text'
      and image_path is null
      and content - 'text' = '{}'
      and jsonb_typeof(content -> 'text') = 'string'
      and private.trim_text(content ->> 'text') <> ''
      and char_length(content ->> 'text') <= 300
    )
    or (
      type = 'photo'
      and image_path is not null
      and content - 'caption' = '{}'
      and (
        content -> 'caption' is null
        or (
          jsonb_typeof(content -> 'caption') = 'string'
          and char_length(content ->> 'caption') <= 100
        )
      )
    )
    or (
      type = 'interests'
      and image_path is null
      and content - 'interests' = '{}'
      and private.is_interest_list(content -> 'interests')
    )
  );

alter table public.posts
  drop constraint posts_caption_length,
  add constraint posts_caption_length
    check (
      caption is null
      or (private.trim_text(caption) <> '' and char_length(caption) <= 300)
    );

alter table public.likes
  drop constraint likes_message_check,
  add constraint likes_message_check
    check (
      message is null
      or (private.trim_text(message) <> '' and char_length(message) <= 300)
    );

alter table public.messages
  drop constraint messages_body_check,
  add constraint messages_body_check
    check (
      body is null
      or (private.trim_text(body) <> '' and char_length(body) <= 2000)
    );

alter table public.reports
  drop constraint reports_details_check,
  add constraint reports_details_check
    check (
      details is null
      or (private.trim_text(details) <> '' and char_length(details) <= 500)
    );

alter table public.groups
  drop constraint groups_title_check,
  add constraint groups_title_check
    check (private.trim_text(title) <> '' and char_length(title) <= 60),
  drop constraint groups_description_check,
  add constraint groups_description_check
    check (
      description is null
      or (
        private.trim_text(description) <> ''
        and char_length(description) <= 500
      )
    );

-- The functions that keep a text, as before with trim_text: a text of
-- blanks only is empty (refused, or none when optional).

-- As in create_likes.
create or replace function public.like_friend(
  friend_id uuid,
  message text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  liker uuid := (select auth.uid());
  kept_message text := nullif(private.trim_text(message), '');
begin
  if not exists (
    select 1 from public.profiles where id = liker and is_complete
  ) or not private.are_friends(liker, friend_id) then
    raise exception 'only a friend can be liked'
      using errcode = 'insufficient_privilege';
  end if;

  if char_length(kept_message) > 300 then
    raise exception 'the message is longer than 300 characters'
      using errcode = 'check_violation';
  end if;

  -- One pair at a time: two likes at once make a single match.
  perform pg_advisory_xact_lock(
    hashtextextended(
      least(liker, friend_id)::text || greatest(liker, friend_id)::text, 0
    )
  );

  if exists (
    select 1 from public.matches as match
    where match.user_a = least(liker, friend_id)
      and match.user_b = greatest(liker, friend_id)
  ) then
    return true;
  end if;

  if exists (
    select 1 from public.like_cooldowns as cooldown
    where cooldown.liker = liker
      and cooldown.liked = friend_id
      and cooldown.removed_at > now() - interval '7 days'
  ) then
    raise exception 'this like was removed less than 7 days ago'
      using errcode = 'program_limit_exceeded';
  end if;

  insert into public.likes (liker, liked, message)
  values (liker, friend_id, kept_message)
  on conflict on constraint likes_pkey
  do update set message = excluded.message;

  if not exists (
    select 1 from public.likes as other
    where other.liker = friend_id and other.liked = liker
  ) then
    return false;
  end if;

  -- The match, and its notification for both, in the same operation.
  insert into public.matches (user_a, user_b)
  values (least(liker, friend_id), greatest(liker, friend_id));
  insert into public.notifications (user_id, kind, other_user_id)
  values (liker, 'match', friend_id), (friend_id, 'match', liker);

  return true;
end;
$$;

-- As in create_reports.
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
      if target_id <> me and private.can_view_profile(target_id) then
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
        and private.can_read_conversation(message.conversation_id);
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
  -- (BusinessRules.postReportsBeforeHidden).
  if target_type = 'post' and (
    select count(*) from public.reports as report
    where report.target_type = 'post'
      and report.target_id = target_id
      and report.reporter_id is not null
  ) >= 3 then
    update public.posts
    set hidden_at = now()
    where id = target_id and hidden_at is null;
  end if;
end;
$$;

-- As in create_events.
create or replace function public.create_event(
  title text,
  description text,
  category public.event_category,
  join_mode public.group_join_mode,
  max_participants integer,
  latitude double precision,
  longitude double precision,
  device_latitude double precision,
  device_longitude double precision,
  starts_at timestamptz,
  ends_at timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  place extensions.geography;
  new_id uuid;
begin
  if not exists (
    select 1 from public.profiles where id = me and is_complete
  ) then
    raise exception 'the profile must be complete to organize'
      using errcode = 'insufficient_privilege';
  end if;

  place := private.check_event(starts_at, latitude, longitude,
    device_latitude, device_longitude);

  -- BusinessRules.upcomingEventsMax.
  if (
    select count(*) from public.groups as event
    where event.organizer_id = me and event.visible_until > now()
  ) >= 3 then
    raise exception 'too many upcoming events'
      using errcode = 'program_limit_exceeded';
  end if;

  insert into public.groups (organizer_id, title, description, category,
    join_mode, max_participants, exact_geog, starts_at, ends_at)
  values (me, private.trim_text(title),
    nullif(private.trim_text(description), ''), category, join_mode,
    max_participants, place, starts_at, ends_at)
  returning id into new_id;

  insert into public.group_members (group_id, user_id, role)
  values (new_id, me, 'organizer');

  return new_id;
end;
$$;

-- As in add_event_participation.
create or replace function public.update_event(
  event_id uuid,
  title text,
  description text,
  category public.event_category,
  join_mode public.group_join_mode,
  max_participants integer,
  latitude double precision,
  longitude double precision,
  device_latitude double precision,
  device_longitude double precision,
  starts_at timestamptz,
  ends_at timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  event public.groups;
  changed_event public.groups;
  place extensions.geography;
begin
  select * into event
  from public.groups as existing
  where existing.id = event_id
    and existing.organizer_id = me
    and existing.visible_until > now()
  for update;

  if event.id is null then
    raise exception 'no such event of the user'
      using errcode = 'no_data_found';
  end if;

  -- An event that has started keeps its start; the rest is checked.
  place := private.check_event(
    case when starts_at = event.starts_at then now() + interval '1 second'
      else starts_at end,
    latitude, longitude, device_latitude, device_longitude);

  if max_participants < private.event_participants(event_id) then
    raise exception 'the maximum is under the accepted participants'
      using errcode = 'check_violation';
  end if;

  update public.groups as changed
  set title = private.trim_text(update_event.title),
    description = nullif(private.trim_text(update_event.description), ''),
    category = update_event.category,
    join_mode = update_event.join_mode,
    max_participants = update_event.max_participants,
    exact_geog = place,
    starts_at = update_event.starts_at,
    ends_at = update_event.ends_at
  where changed.id = event_id
  returning changed.* into changed_event;

  if changed_event.starts_at is distinct from event.starts_at
    or changed_event.ends_at is distinct from event.ends_at
    or not extensions.st_equals(
      changed_event.exact_geog::extensions.geometry,
      event.exact_geog::extensions.geometry)
  then
    perform private.notify_event_members(changed_event, 'event_changed',
      false);
  end if;
end;
$$;

-- Suspended accounts and messages -----------------------------------------------

-- As in create_messaging, and nothing for a suspended user, nor, in a
-- private conversation, with a suspended friend. The messages (their
-- policy) and Realtime go through it: a suspended account receives nothing
-- live during the hour its token stays valid, and the friend whose
-- conversation is open stops receiving too.
create or replace function private.can_read_conversation(
  conversation_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not private.is_suspended((select auth.uid()))
    and exists (
      select 1
      from public.conversation_members as member
      join public.conversations as conversation
        on conversation.id = member.conversation_id
      where member.conversation_id = can_read_conversation.conversation_id
        and member.user_id = (select auth.uid())
        and (
          conversation.kind <> 'private'
          or (
            not private.is_blocked(conversation.user_a, conversation.user_b)
            and not private.is_suspended(conversation.user_a)
            and not private.is_suspended(conversation.user_b)
          )
        )
    );
$$;

-- As in create_messaging, with trim_text, and a suspended user cannot
-- write, nor anyone to a suspended friend (insufficient_privilege).
create or replace function public.send_message(
  conversation_id uuid,
  body text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  conversation public.conversations;
  sent_body text := private.trim_text(body);
  new_id uuid;
begin
  select * into conversation
  from public.conversations as existing
  where existing.id = conversation_id;

  if conversation.id is null
    or private.is_suspended(me)
    or not exists (
      select 1 from public.conversation_members as member
      where member.conversation_id = conversation_id and member.user_id = me
    )
    or (
      conversation.kind = 'private'
      and (
        not private.are_friends(conversation.user_a, conversation.user_b)
        or private.is_suspended(conversation.user_a)
        or private.is_suspended(conversation.user_b)
      )
    )
  then
    raise exception 'the user cannot write in this conversation'
      using errcode = 'insufficient_privilege';
  end if;

  if sent_body is null or sent_body = '' or char_length(sent_body) > 2000 then
    raise exception 'a message has from 1 to 2000 characters'
      using errcode = 'check_violation';
  end if;

  insert into public.messages (conversation_id, sender_id, body)
  values (conversation_id, me, sent_body)
  returning id into new_id;

  -- Their own message is read.
  update public.conversation_members as member
  set last_read_at = now()
  where member.conversation_id = conversation_id and member.user_id = me;

  return new_id;
end;
$$;

-- Events ------------------------------------------------------------------------

-- As in add_event_participation, without the suspended members, hidden
-- everywhere else too.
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
  join public.group_members as mine
    on mine.group_id = member.group_id
    and mine.user_id = (select auth.uid())
    and mine.status = 'accepted'
  where member.group_id = event_members.event_id
    and profile.is_complete
    and not private.is_suspended(member.user_id)
    and (member.status = 'accepted' or mine.role = 'organizer')
  order by member.role = 'organizer' desc, member.status, member.joined_at;
$$;

-- As in add_event_participation, and an event the user was removed from,
-- or refused, is no longer shown to them: they could not join it anyway.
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
    );
$$;
