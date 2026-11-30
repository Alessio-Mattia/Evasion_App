begin;

create extension if not exists pgtap with schema extensions;

select plan(16);

-- Fixtures --------------------------------------------------------------------
-- Alice and Bob are friends; Bob has a post for everyone and is signed in.
-- Carol is someone else.

create temp table people (name text primary key, id uuid not null);
grant select on people to authenticated;

create function pg_temp.user_id(person text)
returns uuid
language sql
as $$
  select id from people where name = person;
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

-- Whether viewer sees the profile of person.
create function pg_temp.sees(viewer text, person text)
returns boolean
language sql
as $$
  select pg_temp.count_as(viewer, format(
    'select 1 from public.get_public_profile(%L)', pg_temp.user_id(person)
  )) = 1;
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol']) as name;

insert into auth.users (id, email, email_confirmed_at)
select id, name || '@example.com', now() from people;

insert into storage.objects (bucket_id, name, owner_id, metadata)
select 'avatars', id::text || '/a.jpg', id, '{"mimetype": "image/jpeg"}'
from people;

update public.profiles as profile
set display_name = initcap(people.name), gender = 'other',
  birth_date = '2000-01-01', avatar_path = profile.id::text || '/a.jpg'
from people
where people.id = profile.id;

insert into public.friendships (user_a, user_b)
select least(pg_temp.user_id('alice'), pg_temp.user_id('bob')),
  greatest(pg_temp.user_id('alice'), pg_temp.user_id('bob'));

insert into public.posts (author_id, image_path, exact_geog, expires_at)
values (pg_temp.user_id('bob'), pg_temp.user_id('bob')::text || '/p.jpg',
  'POINT(6.5668 46.5191)', now() + interval '1 day');

-- Bob is signed in.
insert into auth.sessions (id, user_id)
values (gen_random_uuid(), pg_temp.user_id('bob'));

select ok(pg_temp.sees('alice', 'bob'), 'before: Alice sees Bob');

-- Suspended for a week --------------------------------------------------------

select private.suspend_user(pg_temp.user_id('bob'), interval '7 days',
  'Harcèlement');

select ok(
  (select banned_until between now() + interval '6 days'
     and now() + interval '8 days'
   from auth.users where id = pg_temp.user_id('bob')),
  'Supabase Auth refuses their sign-in for the time of the suspension'
);
select is(
  (select count(*)::int from auth.sessions
   where user_id = pg_temp.user_id('bob')),
  0,
  'their open sessions are closed'
);
select ok(not pg_temp.sees('alice', 'bob'), 'nobody sees their profile');
select is(
  pg_temp.count_as('carol', 'select 1 from public.posts_public'),
  0,
  'nor their posts'
);
select is(
  pg_temp.count_as('alice', 'select 1 from public.my_friends()'),
  0,
  'they disappear from their friends'' list'
);
select ok(
  not pg_temp.sees('bob', 'alice'),
  'with a token still valid, a suspended user sees nobody'
);

-- For good, lifted, over ------------------------------------------------------

select private.suspend_user(pg_temp.user_id('bob'), null, 'Récidive');

select ok(
  (select banned_until > now() + interval '99 years'
   from auth.users where id = pg_temp.user_id('bob')),
  'a suspension for good bans for good'
);
select is(
  (select suspended_until from private.suspensions
   where user_id = pg_temp.user_id('bob')),
  null,
  'suspending again replaces the suspension'
);

select private.lift_suspension(pg_temp.user_id('bob'));

select ok(
  (select banned_until is null from auth.users
   where id = pg_temp.user_id('bob')),
  'lifting the suspension lets them sign in again'
);
select ok(pg_temp.sees('alice', 'bob'), 'and they are seen again');

select private.suspend_user(pg_temp.user_id('bob'), interval '1 day', 'Spam');
update private.suspensions set suspended_until = now() - interval '1 minute';

select ok(
  pg_temp.sees('alice', 'bob'),
  'a suspension for a while ends by itself'
);

select throws_ok(
  format('select private.suspend_user(%L, interval %L, %L)',
    pg_temp.user_id('carol'), '-1 day', 'Spam'),
  '23514', null, 'a suspension lasts a positive time'
);

-- Access ----------------------------------------------------------------------

select is(
  pg_temp.try('alice', format(
    'select private.suspend_user(%L, null, %L)', pg_temp.user_id('carol'),
    'Spam')),
  'error 42501',
  'nobody suspends from the app'
);
select is(
  pg_temp.try('alice', format(
    'select private.lift_suspension(%L)', pg_temp.user_id('bob'))),
  'error 42501',
  'nobody lifts a suspension from the app'
);
select is(
  pg_temp.try('alice', 'select * from private.suspensions'),
  'error 42501',
  'nobody reads the suspensions from the app'
);

select * from finish();

rollback;
