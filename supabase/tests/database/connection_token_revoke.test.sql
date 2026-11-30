begin;

create extension if not exists pgtap with schema extensions;

select plan(7);

-- Fixtures --------------------------------------------------------------------
-- Alice and Eve each show a QR code; Bob scans them.

create temp table people (name text primary key, id uuid not null);
create temp table kept (name text primary key, value text);
grant select on people to authenticated;
grant select, insert on kept to authenticated;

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

-- Bob scans the token kept as key.
create function pg_temp.bob_scans(key text)
returns text
language sql
as $$
  select pg_temp.try('bob', format(
    'select public.scan_connection_token(%L)',
    (select value from kept where name = key)
  ));
$$;

-- Whether a and b are friends.
create function pg_temp.friends(a text, b text)
returns boolean
language sql
as $$
  select private.are_friends(pg_temp.user_id(a), pg_temp.user_id(b));
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'eve']) as name;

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

select pg_temp.act_as('alice');
insert into kept
select 'alice token', token from public.create_connection_token();
select pg_temp.act_as('eve');
insert into kept
select 'eve token', token from public.create_connection_token();
reset role;

-- Revoking --------------------------------------------------------------------

-- Eve tries to revoke: only her own token goes.
select pg_temp.try('eve', 'select public.revoke_connection_token()');

select is(
  pg_temp.bob_scans('eve token'),
  'error P0002',
  'a revoked QR code fails like an expired one'
);
select is(
  pg_temp.bob_scans('alice token'),
  'done',
  'nobody can revoke the QR code of someone else'
);
select ok(pg_temp.friends('alice', 'bob'), 'the scan made them friends');

-- Alice leaves the screen after the scan.
select is(
  pg_temp.try('alice', 'select public.revoke_connection_token()'),
  'done',
  'revoking after a scan works, and again does nothing'
);
select ok(
  pg_temp.friends('alice', 'bob'),
  'revoking keeps the friendship a scan made'
);

select pg_temp.act_as('alice');
select is(
  (select display_name from public.connection_token_scan(
     (select value from kept where name = 'alice token'))),
  'Bob',
  'the screen still tells who scanned it'
);
reset role;

select ok(
  not has_function_privilege(
    'anon', 'public.revoke_connection_token()', 'execute'),
  'signed-out users cannot call it'
);

select * from finish();

rollback;
