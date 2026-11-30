-- How close two people came when they crossed (#68): the smallest distance
-- between their positions during the hour of the crossing. It is kept
-- rounded to 10 m (BusinessRules.crossingDistanceRoundingMeters), but never
-- read as such: my_crossings shows only a band ("less than 50 m", "less than
-- 100 m"...), and only once the hour of the crossing is over. Someone faking
-- their GPS could otherwise walk around and watch the distance drop ("hot or
-- cold") to find the other person. The QR code connection remains the proof
-- of a real meetup: GPS is off by 5 to 30 m, and the two positions can be up
-- to 3 minutes apart.

-- Null for the crossings recorded before this migration.
alter table public.crossings
  add column distance_m integer
  check (distance_m >= 10 and distance_m % 10 = 0);

-- Detection, as before, with the distance. For a pair already crossed within
-- the hour (BusinessRules.crossingRepeatInterval), no new crossing: the
-- distance becomes the smaller one, while the time and the zone stay those of
-- the first contact. Every rule of a crossing (radii, criteria, invisible
-- users, blocks, vehicles) applies to that update too.
create or replace function private.detect_crossings(reporter uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  with candidate as (
    select
      least(reporter, other.user_id) as user_a,
      greatest(reporter, other.user_id) as user_b,
      private.grid_point(
        -- The midpoint: the two positions are at most 5 km apart, so their
        -- plain average in degrees is close enough.
        extensions.st_centroid(
          extensions.st_collect(
            mine.geog::extensions.geometry,
            other.geog::extensions.geometry
          )
        )::extensions.geography,
        greatest(
          100,
          least(
            my_settings.detection_radius_m,
            other_settings.detection_radius_m
          )
        )
      ) as zone,
      -- BusinessRules.crossingDistanceRoundingMeters.
      greatest(
        10,
        round(extensions.st_distance(mine.geog, other.geog) / 10) * 10
      )::integer as distance_m
    from public.user_locations as mine
    join public.user_settings as my_settings
      on my_settings.user_id = mine.user_id
    join public.profiles as me on me.id = mine.user_id
    join public.user_locations as other
      on other.user_id <> mine.user_id
      -- A first cut with the largest radius allowed
      -- (BusinessRules.maxDetectionRadiusMeters), which the spatial index
      -- answers quickly; the real radii are checked below.
      and extensions.st_dwithin(mine.geog, other.geog, 5000)
    join public.user_settings as other_settings
      on other_settings.user_id = other.user_id
    join public.profiles as them on them.id = other.user_id
    where mine.user_id = reporter
      and not mine.is_moving_fast
      and not other.is_moving_fast
      -- BusinessRules.crossingMaxPositionAge.
      and other.recorded_at >= now() - interval '3 minutes'
      and my_settings.location_mode <> 'invisible'
      and other_settings.location_mode <> 'invisible'
      and me.is_complete
      and them.is_complete
      -- Each one is within the other's radius: the smaller of the two.
      and extensions.st_dwithin(
        mine.geog,
        other.geog,
        least(my_settings.detection_radius_m, other_settings.detection_radius_m)
      )
      -- Each one matches the other's criteria.
      and them.gender = any (my_settings.pref_genders)
      and me.gender = any (other_settings.pref_genders)
      and private.age_of(them.birth_date)
        between my_settings.pref_age_min
        and coalesce(my_settings.pref_age_max, 1000)
      and private.age_of(me.birth_date)
        between other_settings.pref_age_min
        and coalesce(other_settings.pref_age_max, 1000)
      and not private.is_blocked(reporter, other.user_id)
  ),
  -- A pair crossed within the hour keeps the smaller distance.
  closer as (
    update public.crossings as recent
    set distance_m = least(recent.distance_m, candidate.distance_m)
    from candidate
    where recent.user_a = candidate.user_a
      and recent.user_b = candidate.user_b
      and recent.crossed_at > now() - interval '1 hour'
    returning recent.id
  )
  -- At most one crossing per hour for a pair
  -- (BusinessRules.crossingRepeatInterval). Both parts of this statement
  -- see the crossings as they were before it.
  insert into public.crossings (user_a, user_b, zone, distance_m)
  select candidate.user_a, candidate.user_b, candidate.zone,
    candidate.distance_m
  from candidate
  where not exists (
    select 1 from public.crossings as recent
    where recent.user_a = candidate.user_a
      and recent.user_b = candidate.user_b
      and recent.crossed_at > now() - interval '1 hour'
  );
$$;

-- The band shown for a distance: its upper bound, in metres
-- (BusinessRules.crossingDistanceBandsMeters). The largest one is the
-- largest radius, so every crossing fits in a band.
create function private.crossing_distance_band(distance_m integer)
returns integer
language sql
immutable
-- Null for a crossing without a distance (least() would ignore the null).
strict
set search_path = ''
as $$
  select min(band)
  from unnest(array[50, 100, 200, 500, 1000, 2000, 5000]) as band
  where band >= least(distance_m, 5000);
$$;

revoke all on function private.crossing_distance_band(integer) from public;

-- my_crossings, with the distance band as a last column: null while the hour
-- of the crossing goes on (BusinessRules.crossingRepeatInterval), since the
-- distance can still drop, and for older crossings. A function cannot change
-- the columns it returns in place: it is dropped and created again, with its
-- access rules. Apps that do not know the column ignore it.
drop function public.my_crossings();

create function public.my_crossings()
returns table (
  id uuid,
  user_id uuid,
  display_name text,
  age integer,
  avatar_path text,
  is_student_verified boolean,
  crossed_at timestamptz,
  latitude double precision,
  longitude double precision,
  distance_below_m integer
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    crossing.id,
    person.id,
    person.display_name,
    person.age,
    person.avatar_path,
    person.is_student_verified,
    date_bin(
      interval '30 minutes',
      crossing.crossed_at + interval '15 minutes',
      timestamptz '2000-01-01 00:00:00+00'
    ),
    extensions.st_y(crossing.zone::extensions.geometry),
    extensions.st_x(crossing.zone::extensions.geometry),
    case
      when crossing.crossed_at <= now() - interval '1 hour'
      then private.crossing_distance_band(crossing.distance_m)
    end
  from public.crossings as crossing
  cross join lateral public.get_public_profile(
    case
      when crossing.user_a = (select auth.uid()) then crossing.user_b
      else crossing.user_a
    end
  ) as person
  where (select auth.uid()) in (crossing.user_a, crossing.user_b)
    -- BusinessRules.crossingHistory.
    and crossing.crossed_at > now() - interval '7 days'
  order by crossing.crossed_at desc
  limit 500;
$$;

revoke all on function public.my_crossings() from public, anon;
grant execute on function public.my_crossings() to authenticated;
