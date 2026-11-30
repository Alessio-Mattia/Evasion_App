-- Taking part in events: joining, requests, leaving, removing, the member
-- list, and the in-app notifications about events.
--
-- Rules (validated, provisional):
-- - an open event is joined at once while there is room; an event on
--   request waits for the organizer, who accepts or refuses (a refusal is
--   not notified);
-- - an event can be joined until it leaves the map, also once started;
-- - anyone leaves at any time; the organizer removes members, who are told
--   neutrally; someone removed, or whose request was refused, cannot join
--   that event again nor ask again, and is not told why;
-- - an organizer who leaves, or deletes their account, hands the event over
--   to the member who arrived first, who is told; alone, the event is
--   deleted;
-- - inside an event, blocks do not apply: members see each other there, and
--   nowhere else (hiding the event instead would let anyone keep someone
--   out of events just by blocking them). Whoever blocked someone always
--   knows when the two are members together: warned before joining, or
--   told when the blocked person becomes a member after them. Never the
--   other way round.

-- Notifications about events -------------------------------------------------

-- The event concerned, and its title, kept when the event is deleted.
alter table public.notifications
  add column group_id uuid references public.groups (id) on delete set null,
  add column group_title text;

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in (
    'match', 'match_cancelled',
    -- To the organizer; other_user_id asked to join.
    'event_request',
    -- From the organizer (other_user_id) to a member or a requester.
    'event_accepted', 'event_changed', 'event_cancelled', 'event_removed',
    -- Without other_user_id: to a member, someone they blocked became a
    -- member too (who, they see in the member list); to the member who
    -- now organizes an event, its organizer having left.
    'event_blocked_member_joined', 'event_handed_over'
  ));
alter table public.notifications add constraint notifications_event_title
  check ((kind like 'event\_%') = (group_title is not null));

alter table public.notifications alter column other_user_id drop not null;
alter table public.notifications add constraint notifications_other_user
  check (
    (other_user_id is null)
    = (kind in ('event_blocked_member_joined', 'event_handed_over'))
  );

-- As in create_likes, with the event concerned. user_id, display_name and
-- avatar_path are null for a notification about an event without a person,
-- or whose person the user cannot see elsewhere.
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
  group_title text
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
    notification.group_title
  from public.notifications as notification
  left join lateral public.get_public_profile(
    notification.other_user_id
  ) as person on true
  where notification.user_id = (select auth.uid())
    -- Blocks hide the person, and with them a notification about a like.
    -- One about an event stays, without the person when hidden: inside an
    -- event, blocks do not apply, and some kinds have no person.
    and (person.id is not null or notification.kind like 'event\_%')
  order by notification.created_at desc
  limit 100;
$$;

revoke all on function public.my_notifications() from public, anon;
grant execute on function public.my_notifications() to authenticated;

-- Tells the members of event, organizer left out, and with requests its
-- pending requesters too, what happened (kind), from the organizer.
create function private.notify_event_members(
  event public.groups,
  kind text,
  with_requests boolean
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications (user_id, kind, other_user_id, group_id,
    group_title)
  select member.user_id, kind, event.organizer_id,
    -- A cancelled event is deleted: only its title stays.
    case when kind = 'event_cancelled' then null else event.id end,
    event.title
  from public.group_members as member
  where member.group_id = event.id
    and member.user_id <> event.organizer_id
    and (member.status = 'accepted' or with_requests);
$$;

revoke all on function private.notify_event_members(
  public.groups, text, boolean
) from public;

-- newcomer just became an accepted member of event: the accepted members
-- who blocked them are told, except actor (who made it happen, knowing it).
-- newcomer learns nothing.
create function private.notify_blockers_of_newcomer(
  event public.groups,
  newcomer uuid,
  actor uuid
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications (user_id, kind, group_id, group_title)
  select member.user_id, 'event_blocked_member_joined', event.id, event.title
  from public.group_members as member
  join public.blocks as block
    on block.blocker_id = member.user_id and block.blocked_id = newcomer
  where member.group_id = event.id
    and member.status = 'accepted'
    and member.user_id not in (newcomer, actor);
$$;

revoke all on function private.notify_blockers_of_newcomer(
  public.groups, uuid, uuid
) from public;

-- Who cannot come back ---------------------------------------------------------

-- People removed from an event, or whose request was refused: they cannot
-- join it nor ask again, and are told nothing more than for an event they
-- cannot see. Kept as long as the event.
create table public.group_exclusions (
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  excluded_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

alter table public.group_exclusions enable row level security;
revoke all on public.group_exclusions from anon, authenticated;

-- Written and read through the functions below only.
create policy "Group exclusions are not accessible from the app"
  on public.group_exclusions for all to anon, authenticated
  using (false) with check (false);

-- Handing over ---------------------------------------------------------------

-- The organizer of event_id goes: the accepted member who arrived first
-- organizes it from now on, and is told. Alone, the event is deleted, and
-- its pending requesters are told it is cancelled.
create function private.hand_over_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups;
  next_organizer uuid;
begin
  select * into event from public.groups as existing
  where existing.id = event_id for update;
  if event.id is null then
    return;
  end if;

  select member.user_id into next_organizer
  from public.group_members as member
  where member.group_id = event_id
    and member.user_id <> event.organizer_id
    and member.status = 'accepted'
  order by member.joined_at, member.user_id
  limit 1;

  if next_organizer is null then
    perform private.notify_event_members(event, 'event_cancelled', true);
    delete from public.groups as gone where gone.id = event_id;
    return;
  end if;

  delete from public.group_members as member
  where member.group_id = event_id and member.user_id = event.organizer_id;
  update public.group_members as member
  set role = 'organizer'
  where member.group_id = event_id and member.user_id = next_organizer;
  update public.groups as changed
  set organizer_id = next_organizer
  where changed.id = event_id;
  insert into public.notifications (user_id, kind, group_id, group_title)
  values (next_organizer, 'event_handed_over', event_id, event.title);
end;
$$;

revoke all on function private.hand_over_event(uuid) from public;

-- Deleting an account hands its events over too, instead of deleting them.
-- Its notifications to others go with it (other_user_id).
create function private.hand_over_events_of_deleted_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  event_id uuid;
begin
  for event_id in
    select event.id from public.groups as event
    where event.organizer_id = old.id
  loop
    perform private.hand_over_event(event_id);
  end loop;
  return old;
end;
$$;

revoke all on function private.hand_over_events_of_deleted_user()
  from public;

create trigger on_auth_user_deleted_hand_over_events
  before delete on auth.users
  for each row execute function private.hand_over_events_of_deleted_user();

-- Joining and leaving --------------------------------------------------------

-- Accepted members of event_id.
create function private.event_participants(event_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.group_members as member
  where member.group_id = event_id and member.status = 'accepted';
$$;

revoke all on function private.event_participants(uuid) from public;

-- Joins event_id and returns where the user stands: accepted at once for an
-- open event (the members who blocked the user are told), pending for one
-- on request (its organizer is told, once until they read it). Joining
-- again returns where they stand. Only while it is on the map.
--
-- Fails with:
-- - insufficient_privilege for an incomplete profile;
-- - no_data_found when the user cannot see it, it is over, or they were
--   removed from it or refused;
-- - program_limit_exceeded when an open event is full.
create function public.join_event(event_id uuid)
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

-- Leaves event_id, or withdraws a request. The organizer hands it over to
-- the member who arrived first; alone, the event is deleted. Leaving an
-- event the user is not in does nothing.
create function public.leave_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
begin
  if exists (
    select 1 from public.groups as event
    where event.id = event_id and event.organizer_id = me
  ) then
    perform private.hand_over_event(event_id);
    return;
  end if;

  delete from public.group_members as member
  where member.group_id = event_id and member.user_id = me;
end;
$$;

-- The organizer's decisions --------------------------------------------------

-- The event_id organized by the signed-in user, not over, locked; fails with
-- no_data_found otherwise.
create function private.my_event(event_id uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups;
begin
  select * into event from public.groups as existing
  where existing.id = event_id
    and existing.organizer_id = (select auth.uid())
    and existing.visible_until > now()
  for update;
  if event.id is null then
    raise exception 'no such event of the user'
      using errcode = 'no_data_found';
  end if;
  return event;
end;
$$;

revoke all on function private.my_event(uuid) from public;

-- Accepts the request of user_id, who is told. The members who blocked them
-- are told too, and they are, if someone they blocked became a member while
-- they waited (they were warned only about those there when they asked).
-- Fails with no_data_found without such a request or event, and
-- program_limit_exceeded when full.
create function public.accept_request(event_id uuid, user_id uuid)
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

-- Refuses the request of user_id, who is not told and cannot ask again.
-- Fails with no_data_found without such a request or event.
create function public.refuse_request(event_id uuid, user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
begin
  perform private.my_event(event_id);
  delete from public.group_members as member
  where member.group_id = event_id
    and member.user_id = user_id
    and member.status = 'pending';
  if not found then
    raise exception 'no such request'
      using errcode = 'no_data_found';
  end if;

  insert into public.group_exclusions (group_id, user_id)
  values (event_id, user_id);
end;
$$;

-- Removes the member user_id, who is told neutrally and cannot join again.
-- Fails with no_data_found without such a member or event.
create function public.remove_member(event_id uuid, user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups := private.my_event(event_id);
begin
  delete from public.group_members as member
  where member.group_id = event_id
    and member.user_id = user_id
    and member.user_id <> event.organizer_id
    and member.status = 'accepted';
  if not found then
    raise exception 'no such member'
      using errcode = 'no_data_found';
  end if;

  insert into public.group_exclusions (group_id, user_id)
  values (event_id, user_id);

  insert into public.notifications (user_id, kind, other_user_id, group_id,
    group_title)
  values (user_id, 'event_removed', event.organizer_id, event_id,
    event.title);
end;
$$;

-- Members ----------------------------------------------------------------------

-- The members of event_id, for its accepted members only: the organizer
-- first, then by arrival. The organizer also sees the pending requests.
-- Blocks do not apply here: members see each other inside the event.
create function public.event_members(event_id uuid)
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
    and (member.status = 'accepted' or mine.role = 'organizer')
  order by member.role = 'organizer' desc, member.status, member.joined_at;
$$;

-- Changing and cancelling, now told -------------------------------------------

-- As in create_events, and the members are told when the date or the place
-- changes.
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
  set title = btrim(update_event.title),
    description = nullif(btrim(update_event.description), ''),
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

-- As in create_events, and the members and requesters are told.
create or replace function public.cancel_event(event_id uuid)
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
  where existing.id = event_id and existing.organizer_id = (select auth.uid())
  for update;
  if event.id is null then
    raise exception 'no such event of the user'
      using errcode = 'no_data_found';
  end if;

  perform private.notify_event_members(event, 'event_cancelled', true);
  delete from public.groups as gone where gone.id = event_id;
end;
$$;

-- Reading, with the warning about blocks ----------------------------------------

-- As in create_events, and whether someone the user blocked is an accepted
-- member (never whether someone blocked the user). An event the user is in
-- stays visible to them whoever organizes it.
drop function public.event_details(uuid);
drop function private.visible_events();

create function private.visible_events()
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
    and (event.visible_until > now() or mine.status = 'accepted');
$$;

revoke all on function private.visible_events() from public;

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
  has_blocked_participant boolean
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
    event.my_status, event.has_blocked_participant
  from private.visible_events() as event
  where event.id = event_details.event_id;
$$;

-- Access to the functions ----------------------------------------------------

revoke all on function public.join_event(uuid) from public, anon;
revoke all on function public.leave_event(uuid) from public, anon;
revoke all on function public.accept_request(uuid, uuid) from public, anon;
revoke all on function public.refuse_request(uuid, uuid) from public, anon;
revoke all on function public.remove_member(uuid, uuid) from public, anon;
revoke all on function public.event_members(uuid) from public, anon;
revoke all on function public.event_details(uuid) from public, anon;

grant execute on function public.join_event(uuid) to authenticated;
grant execute on function public.leave_event(uuid) to authenticated;
grant execute on function public.accept_request(uuid, uuid) to authenticated;
grant execute on function public.refuse_request(uuid, uuid) to authenticated;
grant execute on function public.remove_member(uuid, uuid) to authenticated;
grant execute on function public.event_members(uuid) to authenticated;
grant execute on function public.event_details(uuid) to authenticated;
