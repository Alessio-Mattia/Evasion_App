begin;

create extension if not exists pgtap with schema extensions;

select plan(24);

-- Fixtures --------------------------------------------------------------------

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

create function pg_temp.register(person text, token text,
  platform text default 'android')
returns text
language sql
as $$
  select pg_temp.try(person, format(
    'select public.register_push_token(%L, %L)', token, platform));
$$;

-- The devices of person, as one line.
create function pg_temp.devices(person text)
returns text
language sql
as $$
  select coalesce(string_agg(token || ' ' || platform, ', ' order by token),
    'none')
  from public.push_tokens
  where user_id = pg_temp.user_id(person);
$$;

-- person sets their notification preferences to prefs.
create function pg_temp.set_prefs(person text, prefs text)
returns text
language sql
as $$
  select pg_temp.try(person, format(
    'update public.user_settings set notification_prefs = %L::jsonb
     where user_id = %L', prefs, pg_temp.user_id(person)));
$$;

insert into people (name, id)
select name, gen_random_uuid() from unnest(array['alice', 'bob']) as name;

insert into auth.users (id, email, email_confirmed_at)
select id, name || '@example.com', now() from people;

-- Registering -----------------------------------------------------------------

select is(pg_temp.register('alice', 'phone-a'), 'done',
  'a user registers their device');
select is(pg_temp.devices('alice'), 'phone-a android', 'which is kept');

update public.push_tokens set updated_at = now() - interval '1 day';
select is(pg_temp.register('alice', 'phone-a', 'ios'), 'done',
  'registering again');
select is(pg_temp.devices('alice'), 'phone-a ios',
  'updates the device, once');
select ok(
  (select updated_at > now() - interval '1 minute' from public.push_tokens
   where token = 'phone-a'),
  'and when it was last seen'
);

select is(pg_temp.register('bob', 'phone-a'), 'done',
  'another account signs in on the same phone');
select is(pg_temp.devices('bob') || ' / ' || pg_temp.devices('alice'),
  'phone-a android / none',
  'which moves to it');

select is(pg_temp.register('alice', ''), 'error 23514',
  'never an empty token');
select is(pg_temp.register('alice', repeat('x', 4097)), 'error 23514',
  'nor one too long');
select is(pg_temp.register('alice', 'phone-b', 'windows'), 'error 23514',
  'nor an unknown platform');

reset role;
set local role anon;
select throws_ok(
  $$select public.register_push_token('phone-c', 'android')$$,
  '42501', null, 'visitors register nothing'
);
reset role;

-- At most 10 devices ----------------------------------------------------------

select pg_temp.register('alice', 'device-' || lpad(n::text, 2, '0'))
from generate_series(1, 10) as n;
-- Device 01 was registered the longest ago.
update public.push_tokens set updated_at = now() - interval '1 hour'
where token = 'device-01';
select pg_temp.register('alice', 'device-11');

select is(
  (select count(*)::integer from public.push_tokens
   where user_id = pg_temp.user_id('alice')),
  10,
  'a user keeps at most 10 devices'
);
select ok(
  not exists (select 1 from public.push_tokens where token = 'device-01'),
  'the least recently registered one goes'
);

-- Unregistering ---------------------------------------------------------------

select is(
  pg_temp.try('alice', $$select public.unregister_push_token('phone-a')$$),
  'done',
  'unregistering a device of another account'
);
select is(pg_temp.devices('bob'), 'phone-a android', 'does nothing');
select is(
  pg_temp.try('bob', $$select public.unregister_push_token('phone-a')$$),
  'done',
  'a user unregisters their device'
);
select is(pg_temp.devices('bob'), 'none', 'which is gone');

-- Access ----------------------------------------------------------------------

select is(
  pg_temp.try('alice', 'select count(*) from public.push_tokens'),
  'error 42501',
  'devices are never read from the app'
);
select is(
  pg_temp.try('alice', $$insert into public.push_tokens (token, user_id,
    platform) values ('x', auth.uid(), 'ios')$$),
  'error 42501',
  'nor written'
);

-- Cleanup ---------------------------------------------------------------------

update public.push_tokens set updated_at = now() - interval '61 days'
where token = 'device-02';
select private.purge_old_push_tokens();
select ok(
  not exists (select 1 from public.push_tokens where token = 'device-02')
    and exists (select 1 from public.push_tokens where token = 'device-03'),
  'a device not registered for 60 days is forgotten, the others stay'
);

-- Preferences -----------------------------------------------------------------

select ok(private.wants_push(pg_temp.user_id('alice'), 'messages'),
  'every push is on by default');
select is(pg_temp.set_prefs('alice', '{"messages": false, "groups": true}'),
  'done', 'a user turns a category off');
select ok(
  not private.wants_push(pg_temp.user_id('alice'), 'messages')
    and private.wants_push(pg_temp.user_id('alice'), 'matches'),
  'which only stops that one'
);
select is(
  pg_temp.set_prefs('alice', '{"likes": true}') || ' '
    || pg_temp.set_prefs('alice', '{"messages": "no"}') || ' '
    || pg_temp.set_prefs('alice', '[]'),
  'error 23514 error 23514 error 23514',
  'never an unknown category, a value other than true or false, or a list'
);

select * from finish();

rollback;
