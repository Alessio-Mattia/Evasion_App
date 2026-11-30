-- Public events: a group shown on the map, with a place, a start, an
-- optional end, a category, open or on request, and an optional maximum of
-- participants. This first part creates, changes, cancels and shows them;
-- joining, the member list and the group chat come next.
--
-- Rules (all provisional, mirrored in BusinessRules):
-- - title of at most 60 characters, description of at most 500;
-- - a start in the future, at most 30 days ahead; an end after the start,
--   at most 7 days after it;
-- - a place at most 50 km from the phone's position (sent by the app, as
--   for posts);
-- - at most 3 upcoming events per organizer;
-- - between 2 and 100 participants when there is a maximum.
--
-- An event is on the map until its end, or without one until midnight of
-- the day it starts (Europe/Zurich, the time zone of the launch campus).
-- The group then stays 7 days for its members, and is deleted.
--
-- Places: everyone sees a fuzzy zone (the 300 m cell of posts); only the
-- accepted members see the exact place.

create type public.group_kind as enum ('event');

create type public.event_category as enum (
  'sport', 'study', 'party', 'culture', 'food', 'games', 'outdoors', 'other'
);

create type public.group_join_mode as enum ('open', 'on_request');

create type public.group_role as enum ('organizer', 'member');

create type public.group_member_status as enum ('accepted', 'pending');

create table public.groups (
  id uuid primary key default gen_random_uuid(),
  kind public.group_kind not null default 'event',
  organizer_id uuid not null references auth.users (id) on delete cascade,
  title text not null
    check (btrim(title) <> '' and char_length(title) <= 60),
  description text check (
    description is null
    or (btrim(description) <> '' and char_length(description) <= 500)
  ),
  category public.event_category not null,
  join_mode public.group_join_mode not null default 'open',
  max_participants integer check (max_participants between 2 and 100),
  -- Never readable by users: only through the functions below, for the
  -- accepted members.
  exact_geog extensions.geography(Point, 4326) not null,
  -- What everyone else sees.
  display_geog extensions.geography(Point, 4326) generated always as (
    private.fuzzy_point(exact_geog)
  ) stored,
  starts_at timestamptz not null,
  ends_at timestamptz,
  -- Set by a trigger: ends_at, or midnight of the start day.
  visible_until timestamptz not null,
  created_at timestamptz not null default now(),
  -- At most 7 days long (BusinessRules.eventMaxDuration).
  constraint groups_duration check (
    ends_at is null
    or (ends_at > starts_at and ends_at <= starts_at + interval '7 days')
  )
);

create index groups_display_geog_idx on public.groups
  using gist (display_geog);
create index groups_visible_until_idx on public.groups (visible_until);
create index groups_organizer_id_idx on public.groups
  (organizer_id, visible_until);

create table public.group_members (
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role public.group_role not null default 'member',
  status public.group_member_status not null default 'accepted',
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create index group_members_user_id_idx on public.group_members (user_id);

-- Without an end, an event is on the map until midnight of the day it starts
-- (BusinessRules.eventTimeZone).
create function private.set_event_visible_until()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.visible_until := coalesce(
    new.ends_at,
    ((new.starts_at at time zone 'Europe/Zurich')::date + 1)::timestamp
      at time zone 'Europe/Zurich'
  );
  return new;
end;
$$;

create trigger groups_set_visible_until
  before insert or update of starts_at, ends_at on public.groups
  for each row execute function private.set_event_visible_until();

-- Access ---------------------------------------------------------------------

alter table public.groups enable row level security;
alter table public.group_members enable row level security;

revoke all on public.groups from anon, authenticated;
revoke all on public.group_members from anon, authenticated;

-- Read and written through the functions below, because of the exact place.
create policy "Groups are not accessible from the app"
  on public.groups for all to anon, authenticated
  using (false) with check (false);

create policy "Group members are not accessible from the app"
  on public.group_members for all to anon, authenticated
  using (false) with check (false);

-- Checks the fields of an event, as create_event and update_event take
-- them, and returns its place. device is where the phone is.
create function private.check_event(
  starts_at timestamptz,
  latitude double precision,
  longitude double precision,
  device_latitude double precision,
  device_longitude double precision
)
returns extensions.geography
language plpgsql
stable
set search_path = ''
as $$
declare
  place extensions.geography := private.point_from(latitude, longitude);
  device extensions.geography :=
    private.point_from(device_latitude, device_longitude);
begin
  if place is null or device is null then
    raise exception 'an event needs a place and the device position'
      using errcode = 'check_violation';
  end if;
  -- BusinessRules.eventPlaceMaxDistanceMeters.
  if not extensions.st_dwithin(place, device, 50000) then
    raise exception 'the place is too far from the device position'
      using errcode = 'check_violation';
  end if;
  -- BusinessRules.eventMaxAdvance.
  if starts_at is null
    or starts_at <= now()
    or starts_at > now() + interval '30 days'
  then
    raise exception 'an event starts in the future, within 30 days'
      using errcode = 'check_violation';
  end if;
  return place;
end;
$$;

revoke all on function private.check_event(
  timestamptz, double precision, double precision, double precision,
  double precision
) from public;

-- Creating, changing, cancelling ----------------------------------------------

-- Creates an event organized by the signed-in user and returns its id.
--
-- Fails with:
-- - insufficient_privilege for an incomplete profile;
-- - check_violation for a field out of the rules above (empty or too long
--   text, start in the past or over 30 days ahead, end before the start or
--   over 7 days after it, place over 50 km from the phone, maximum out of
--   2 to 100);
-- - program_limit_exceeded with 3 upcoming events already.
create function public.create_event(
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
  values (me, btrim(title), nullif(btrim(description), ''), category,
    join_mode, max_participants, place, starts_at, ends_at)
  returning id into new_id;

  insert into public.group_members (group_id, user_id, role)
  values (new_id, me, 'organizer');

  return new_id;
end;
$$;

-- Changes every field of an event of the signed-in user, with the same
-- rules as create_event. A start already passed can stay as it is; the
-- maximum cannot go under the accepted participants.
--
-- Fails with no_data_found when the user does not organize this event or it
-- is over, and like create_event otherwise.
create function public.update_event(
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

  if max_participants < (
    select count(*) from public.group_members as member
    where member.group_id = event_id and member.status = 'accepted'
  ) then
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
  where changed.id = event_id;
end;
$$;

-- Cancels an event of the signed-in user: it is deleted with its members.
-- Fails with no_data_found when the user does not organize it.
create function public.cancel_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
begin
  delete from public.groups as event
  where event.id = event_id and event.organizer_id = (select auth.uid());
  if not found then
    raise exception 'no such event of the user'
      using errcode = 'no_data_found';
  end if;
end;
$$;

-- Reading --------------------------------------------------------------------

-- The events the signed-in user can see, as the map and the details show
-- them: the exact place for accepted members, the fuzzy zone for everyone
-- else. Events of someone blocked either way, suspended or not complete are
-- left out (can_view_profile). Over events stay visible to their members
-- until they are deleted; the map leaves them out.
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
    (
      select count(*)::integer from public.group_members as member
      where member.group_id = event.id and member.status = 'accepted'
    ),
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
    )
    and (event.visible_until > now() or mine.status = 'accepted');
$$;

revoke all on function private.visible_events() from public;

-- The events on the map in an area, the soonest first: not over yet, in the
-- fuzzy zone, at most 200 (BusinessRules.mapFeedMaxPosts). The same limits
-- as map_feed: an area of at most 50 km on each side.
create function public.events_in_area(
  min_latitude double precision,
  min_longitude double precision,
  max_latitude double precision,
  max_longitude double precision
)
returns table (
  id uuid,
  title text,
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
  my_status public.group_member_status
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  south_west extensions.geography;
  north_east extensions.geography;
  area extensions.geography;
begin
  south_west := private.point_from(min_latitude, min_longitude);
  north_east := private.point_from(max_latitude, max_longitude);
  if south_west is null or north_east is null
    or min_latitude >= max_latitude or min_longitude >= max_longitude
  then
    raise exception 'the area needs a south-west and a north-east corner'
      using errcode = 'check_violation';
  end if;

  -- Height, and width along the edge closer to the equator, the wider one
  -- (BusinessRules.mapFeedMaxAreaSideMeters).
  if extensions.st_distance(
       south_west, private.point_from(max_latitude, min_longitude)
     ) > 50000
     or extensions.st_distance(
       private.point_from(
         case when abs(min_latitude) < abs(max_latitude)
           then min_latitude else max_latitude end,
         min_longitude
       ),
       private.point_from(
         case when abs(min_latitude) < abs(max_latitude)
           then min_latitude else max_latitude end,
         max_longitude
       )
     ) > 50000
     or max_longitude - min_longitude > 180
  then
    raise exception 'the area is larger than 50 km on a side'
      using errcode = 'check_violation';
  end if;

  area := extensions.st_makeenvelope(
    min_longitude, min_latitude, max_longitude, max_latitude, 4326
  )::extensions.geography;

  return query
  select event.id, event.title, event.category, event.join_mode,
    event.max_participants, event.participant_count, event.latitude,
    event.longitude, event.is_exact_place, event.starts_at, event.ends_at,
    event.visible_until, event.organizer_id, event.organizer_name,
    event.organizer_avatar_path, event.my_role, event.my_status
  from private.visible_events() as event
  where event.visible_until > now()
    and extensions.st_intersects(event.display_geog, area)
  order by event.starts_at
  limit 200;
end;
$$;

-- One event, with its description, or no row when the user cannot see it:
-- they never learn why.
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
  my_status public.group_member_status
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
    event.my_status
  from private.visible_events() as event
  where event.id = event_details.event_id;
$$;

-- Deleting -------------------------------------------------------------------

-- Deletes the events over for 7 days (BusinessRules.eventKeptAfterEnd),
-- with their members.
create function private.purge_old_events()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.groups where visible_until < now() - interval '7 days';
$$;

revoke all on function private.purge_old_events() from public;

select cron.schedule(
  'purge-old-events',
  '15 * * * *',
  'select private.purge_old_events()'
);

-- Access to the functions ----------------------------------------------------

revoke all on function public.create_event(
  text, text, public.event_category, public.group_join_mode, integer,
  double precision, double precision, double precision, double precision,
  timestamptz, timestamptz
) from public, anon;
revoke all on function public.update_event(
  uuid, text, text, public.event_category, public.group_join_mode, integer,
  double precision, double precision, double precision, double precision,
  timestamptz, timestamptz
) from public, anon;
revoke all on function public.cancel_event(uuid) from public, anon;
revoke all on function public.events_in_area(
  double precision, double precision, double precision, double precision
) from public, anon;
revoke all on function public.event_details(uuid) from public, anon;

grant execute on function public.create_event(
  text, text, public.event_category, public.group_join_mode, integer,
  double precision, double precision, double precision, double precision,
  timestamptz, timestamptz
) to authenticated;
grant execute on function public.update_event(
  uuid, text, text, public.event_category, public.group_join_mode, integer,
  double precision, double precision, double precision, double precision,
  timestamptz, timestamptz
) to authenticated;
grant execute on function public.cancel_event(uuid) to authenticated;
grant execute on function public.events_in_area(
  double precision, double precision, double precision, double precision
) to authenticated;
grant execute on function public.event_details(uuid) to authenticated;
