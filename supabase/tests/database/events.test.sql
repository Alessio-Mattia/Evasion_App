begin;

create extension if not exists pgtap with schema extensions;

select plan(38);

-- Fixtures --------------------------------------------------------------------
-- Alice organizes at the EPFL. Bob sees her events; Carol is blocked by
-- Alice; Dave has not finished his profile.

create temp table people (name text primary key, id uuid not null);
create temp table kept (name text primary key, value uuid);
grant select on people to authenticated;
grant select, insert on kept to authenticated;

create function pg_temp.user_id(person text)
returns uuid
language sql
as $$
  select id from people where name = person;
$$;

create function pg_temp.kept(key text)
returns uuid
language sql
as $$
  select value from kept where name = key;
$$;

create function pg_temp.act_as(person text)
returns void
language plpgsql
as $$
begin
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', pg_temp.user_id(person), 'role',
      'authenticated')::text,
    true
  );
  set local role authenticated;
end;
$$;

-- Runs sql as person: 'done', or the error code.
create function pg_temp.try(person text, sql text)
returns text
language plpgsql
as $$
begin
  perform pg_temp.act_as(person);
  execute sql;
  reset role;
  return 'done';
exception when others then
  reset role;
  return 'error ' || sqlstate;
end;
$$;

-- The call of create_event for an event starting in starts, at the EPFL
-- moved north by place_km, the phone at the EPFL.
create function pg_temp.create_sql(
  title text default 'Foot au bord du lac',
  starts interval default '2 days',
  ends interval default null,
  max_participants integer default null,
  place_km double precision default 0,
  description text default null
)
returns text
language sql
as $$
  select format(
    'select public.create_event(%L, %L, %L, %L, %L, %L, %L, %L, %L, %L, %L)',
    title, description, 'sport', 'open', max_participants,
    46.5191 + place_km / 111.32, 6.5668, 46.5191, 6.5668,
    now() + starts, now() + ends
  );
$$;

-- Creates an event as person and keeps its id as key.
create function pg_temp.create(person text, key text, sql text)
returns void
language plpgsql
as $$
declare
  new_id uuid;
begin
  perform pg_temp.act_as(person);
  execute sql into new_id;
  reset role;
  insert into kept values (key, new_id);
end;
$$;

-- How many of the rows of sql person sees.
create function pg_temp.count_as(person text, sql text)
returns integer
language plpgsql
as $$
declare
  result integer;
begin
  perform pg_temp.act_as(person);
  execute 'select count(*)::int from (' || sql || ') as seen' into result;
  reset role;
  return result;
end;
$$;

-- The map around the EPFL, as person sees it.
create function pg_temp.map_sql()
returns text
language sql
as $$
  select 'select * from public.events_in_area(46.50, 6.55, 46.54, 6.59)';
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave']) as name;

insert into auth.users (id, email, email_confirmed_at)
select id, name || '@example.com', now() from people;

insert into storage.objects (bucket_id, name, owner_id, metadata)
select 'avatars', id::text || '/a.jpg', id, '{"mimetype": "image/jpeg"}'
from people;

update public.profiles as profile
set display_name = initcap(people.name), gender = 'other',
  birth_date = '2000-01-01', avatar_path = profile.id::text || '/a.jpg'
from people
where people.id = profile.id and people.name <> 'dave';

insert into public.blocks (blocker_id, blocked_id)
values (pg_temp.user_id('alice'), pg_temp.user_id('carol'));

-- Creating --------------------------------------------------------------------

select pg_temp.create('alice', 'foot',
  pg_temp.create_sql(title => '  Foot au bord du lac  ',
    description => '   ', max_participants => 10));

select results_eq(
  $$select title, description, organizer_id from public.groups
    where id = pg_temp.kept('foot')$$,
  $$values ('Foot au bord du lac', null::text, pg_temp.user_id('alice'))$$,
  'an event is created, its texts trimmed and a blank description dropped'
);
select results_eq(
  $$select user_id, role::text, status::text from public.group_members
    where group_id = pg_temp.kept('foot')$$,
  $$values (pg_temp.user_id('alice'), 'organizer', 'accepted')$$,
  'its organizer is its first member'
);

-- An event starting the day after tomorrow at 18:00, Zurich time.
select pg_temp.create('alice', 'evening', format(
  'select public.create_event(%L, null, %L, %L, null, 46.5191, 6.5668,
     46.5191, 6.5668, %L)',
  'Apéro', 'food', 'on_request',
  ((current_date + 2)::timestamp + interval '18 hours')
    at time zone 'Europe/Zurich'));

select is(
  (select visible_until from public.groups where id = pg_temp.kept('evening')),
  (current_date + 3)::timestamp at time zone 'Europe/Zurich',
  'without an end, an event is on the map until midnight of its day'
);

select pg_temp.create('alice', 'festival',
  pg_temp.create_sql(title => 'Festival', ends => '5 days'));

select is(
  (select visible_until = ends_at from public.groups
   where id = pg_temp.kept('festival')),
  true,
  'with an end, until its end'
);

-- Rules -----------------------------------------------------------------------

select is(
  pg_temp.try('bob', pg_temp.create_sql(starts => '-1 hour')),
  'error 23514', 'an event starts in the future'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(starts => '31 days')),
  'error 23514', 'at most 30 days ahead'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(starts => '29 days')),
  'done', '29 days ahead is fine'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(starts => '2 days', ends => '1 day')),
  'error 23514', 'an event ends after it starts'
);
select is(
  pg_temp.try('bob',
    pg_temp.create_sql(starts => '1 day', ends => '8 days 1 hour')),
  'error 23514', 'an event lasts at most 7 days'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(place_km => 51)),
  'error 23514', 'a place at most 50 km from the phone'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(place_km => 49)),
  'done', '49 km is fine'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(title => repeat('a', 61))),
  'error 23514', 'a title of at most 60 characters'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(title => '  ')),
  'error 23514', 'a title is required'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(max_participants => 1)),
  'error 23514', 'at least 2 participants'
);
select is(
  pg_temp.try('bob', pg_temp.create_sql(max_participants => 101)),
  'error 23514', 'at most 100 participants'
);
select is(
  pg_temp.try('dave', pg_temp.create_sql()),
  'error 42501', 'an incomplete profile cannot organize'
);
select is(
  pg_temp.try('alice', pg_temp.create_sql()),
  'error 54000', 'at most 3 upcoming events per organizer'
);

-- The map ---------------------------------------------------------------------

create temp table foot_places as
select extensions.st_y(display_geog::extensions.geometry) as fuzzy_latitude,
  extensions.st_y(exact_geog::extensions.geometry) as exact_latitude
from public.groups where id = pg_temp.kept('foot');
grant select on foot_places to authenticated;

select is(
  pg_temp.count_as('bob', pg_temp.map_sql() || format(' where id = %L',
    pg_temp.kept('foot'))),
  1,
  'others see an event on the map'
);

select pg_temp.act_as('bob');
select results_eq(
  format($$select latitude, is_exact_place, participant_count,
      max_participants, organizer_name, my_role::text
    from public.events_in_area(46.50, 6.55, 46.54, 6.59)
    where id = %L$$, pg_temp.kept('foot')),
  $$select fuzzy_latitude, false, 1, 10, 'Alice', null::text
    from foot_places$$,
  'others see the fuzzy zone, and the participants out of the maximum'
);
reset role;

select pg_temp.act_as('alice');
select results_eq(
  format($$select latitude, is_exact_place, my_role::text
    from public.event_details(%L)$$, pg_temp.kept('foot')),
  $$select exact_latitude, true, 'organizer' from foot_places$$,
  'members see the exact place'
);
reset role;

select isnt(
  (select fuzzy_latitude from foot_places),
  (select exact_latitude from foot_places),
  'the fuzzy zone is not the exact place'
);
select is(
  pg_temp.count_as('bob', format(
    'select 1 from public.event_details(%L) where description is null',
    pg_temp.kept('foot'))),
  1,
  'others read the details of an event'
);
select is(
  pg_temp.count_as('carol', pg_temp.map_sql()
    || format(' where organizer_id = %L', pg_temp.user_id('alice'))),
  0,
  'nobody sees the events of someone who blocked them'
);
select is(
  pg_temp.count_as('carol', format(
    'select 1 from public.event_details(%L)', pg_temp.kept('foot'))),
  0,
  'nor their details'
);
select is(
  pg_temp.try('bob', 'select public.events_in_area(46, 6, 47, 7)'),
  'error 23514',
  'the map asks for an area of at most 50 km on a side'
);

-- Changing --------------------------------------------------------------------

select is(
  pg_temp.try('bob', format(
    'select public.update_event(%L, %L, null, %L, %L, null, 46.5191, 6.5668,
       46.5191, 6.5668, now() + interval %L)',
    pg_temp.kept('foot'), 'Pris !', 'sport', 'open', '2 days')),
  'error P0002',
  'only the organizer changes an event'
);
select is(
  pg_temp.try('alice', format(
    'select public.update_event(%L, %L, %L, %L, %L, 4, 46.5291, 6.5668,
       46.5191, 6.5668, now() + interval %L)',
    pg_temp.kept('foot'), 'Foot et pique-nique', 'Prends à boire',
    'outdoors', 'on_request', '3 days')),
  'done',
  'the organizer changes it'
);
select results_eq(
  $$select title, description, category::text, join_mode::text,
      max_participants
    from public.groups where id = pg_temp.kept('foot')$$,
  $$values ('Foot et pique-nique', 'Prends à boire', 'outdoors', 'on_request',
      4)$$,
  'every field changes'
);

insert into public.group_members (group_id, user_id)
select pg_temp.kept('foot'), pg_temp.user_id(name)
from unnest(array['bob', 'carol']) as name;

select is(
  pg_temp.try('alice', format(
    'select public.update_event(%L, %L, null, %L, %L, 2, 46.5191, 6.5668,
       46.5191, 6.5668, now() + interval %L)',
    pg_temp.kept('foot'), 'Foot', 'sport', 'open', '3 days')),
  'error 23514',
  'the maximum cannot go under the accepted participants'
);

-- The event has started: it keeps its start.
update public.groups set starts_at = now() - interval '1 hour',
  ends_at = now() + interval '2 hours'
where id = pg_temp.kept('foot');

select is(
  pg_temp.try('alice', format(
    'select public.update_event(%L, %L, null, %L, %L, null, 46.5191, 6.5668,
       46.5191, 6.5668, (select starts_at from public.event_details(%L)),
       now() + interval %L)',
    pg_temp.kept('foot'), 'Foot', 'sport', 'open', pg_temp.kept('foot'),
    '3 hours')),
  'done',
  'an event that has started can still change, keeping its start'
);

-- Over ------------------------------------------------------------------------

update public.groups set starts_at = now() - interval '3 hours',
  ends_at = now() - interval '1 hour'
where id = pg_temp.kept('foot');

select is(
  pg_temp.count_as('bob', pg_temp.map_sql() || format(' where id = %L',
    pg_temp.kept('foot'))),
  0,
  'an event over leaves the map'
);
select is(
  pg_temp.count_as('alice', format(
    'select 1 from public.event_details(%L)', pg_temp.kept('foot'))),
  1,
  'its members still see it'
);

-- Cancelling ------------------------------------------------------------------

select is(
  pg_temp.try('bob', format('select public.cancel_event(%L)',
    pg_temp.kept('evening'))),
  'error P0002',
  'only the organizer cancels an event'
);
select is(
  pg_temp.try('alice', format('select public.cancel_event(%L)',
    pg_temp.kept('evening'))),
  'done',
  'the organizer cancels it'
);
select is(
  (select count(*)::int from public.groups where id = pg_temp.kept('evening')),
  0,
  'a cancelled event is deleted'
);

-- Deleting --------------------------------------------------------------------

update public.groups
set starts_at = now() - interval '8 days 2 hours',
  ends_at = now() - interval '8 days'
where id = pg_temp.kept('foot');
select private.purge_old_events();

select is(
  (select count(*)::int from public.groups
   where id in (pg_temp.kept('foot'), pg_temp.kept('festival'))),
  1,
  'an event is deleted 7 days after its end, with its members'
);
select is(
  (select schedule from cron.job where jobname = 'purge-old-events'),
  '15 * * * *',
  'the purge runs every hour'
);

-- Access ----------------------------------------------------------------------

select is(
  pg_temp.try('bob', 'select * from public.groups'),
  'error 42501',
  'nobody reads the events directly, nor their exact place'
);

select * from finish();

rollback;
