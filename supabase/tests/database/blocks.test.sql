begin;

create extension if not exists pgtap with schema extensions;

select plan(20);

-- Fixtures --------------------------------------------------------------------
-- Alice is friends with Bob. Erin never completed her profile.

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

-- The first column of the first row of sql, run as person, as text.
create function pg_temp.value_as(person text, sql text)
returns text
language plpgsql
as $$
declare
  result text;
begin
  perform pg_temp.act_as(person);
  execute sql into result;
  reset role;
  return result;
end;
$$;

-- person blocks, or unblocks, other.
create function pg_temp.block(person text, other text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.block_user(%L)',
    pg_temp.user_id(other)));
$$;

create function pg_temp.unblock(person text, other text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.unblock_user(%L)',
    pg_temp.user_id(other)));
$$;

-- The people person blocked, as one line, the latest first.
create function pg_temp.blocked_by(person text)
returns text
language sql
as $$
  select coalesce(pg_temp.value_as(person, $q$
    select string_agg(coalesce(display_name, '(no name)'), ', '
      order by blocked_at desc)
    from public.my_blocked_people()$q$), 'nobody');
$$;

create function pg_temp.friends(a text, b text)
returns boolean
language sql
as $$
  select exists (
    select 1 from public.friendships
    where user_a = least(pg_temp.user_id(a), pg_temp.user_id(b))
      and user_b = greatest(pg_temp.user_id(a), pg_temp.user_id(b))
  );
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'erin']) as name;

insert into auth.users (id, email, email_confirmed_at)
select id, name || '@example.com', now() from people;

update public.profiles as profile
set display_name = initcap(people.name), gender = 'other',
  birth_date = '2000-01-01'
from people
where people.id = profile.id and people.name <> 'erin';

insert into public.friendships (user_a, user_b)
select least(pg_temp.user_id('alice'), pg_temp.user_id('bob')),
  greatest(pg_temp.user_id('alice'), pg_temp.user_id('bob'));

-- Blocking --------------------------------------------------------------------

select is(pg_temp.block('alice', 'bob'), 'done', 'a user blocks someone');
select ok(not pg_temp.friends('alice', 'bob'), 'which ends their friendship');
select is(pg_temp.block('alice', 'bob'), 'done',
  'blocking again says nothing');
select is(pg_temp.blocked_by('alice'), 'Bob', 'and changes nothing');

select is(
  pg_temp.try('alice', format('select public.block_user(%L)',
    gen_random_uuid())),
  'done',
  'an id that belongs to nobody answers the same'
);
select is(pg_temp.blocked_by('alice'), 'Bob', 'and blocks nobody');

select is(pg_temp.block('alice', 'alice'), 'error 23514',
  'nobody blocks themselves');

select is(
  pg_temp.try('alice', format(
    'insert into public.blocks (blocked_id) values (%L)',
    pg_temp.user_id('carol'))),
  'error 42501',
  'blocks are never written directly'
);
select is(
  pg_temp.try('alice', 'delete from public.blocks'),
  'error 42501',
  'nor removed directly'
);

-- The list --------------------------------------------------------------------

select pg_temp.block('carol', 'alice');
select is(pg_temp.blocked_by('alice'), 'Bob',
  'the list never shows who blocked the user');
select is(pg_temp.blocked_by('carol'), 'Alice', 'only whom they blocked');

-- Bob was blocked an hour ago.
update public.blocks set created_at = created_at - interval '1 hour'
where blocked_id = pg_temp.user_id('bob');
select pg_temp.block('alice', 'dave');
-- Dave half an hour ago, Erin now.
update public.blocks set created_at = created_at - interval '30 minutes'
where blocked_id = pg_temp.user_id('dave');
select pg_temp.block('alice', 'erin');
select is(pg_temp.blocked_by('alice'),
  '(no name), Dave, Bob',
  'the latest first'
);
select is(
  pg_temp.value_as('alice', $q$select display_name from public.my_blocked_people()
    order by blocked_at limit 1$q$),
  'Bob',
  'the oldest last'
);
select is(
  pg_temp.value_as('alice', format(
    'select count(*) from public.my_blocked_people() where user_id = %L
       and display_name is null', pg_temp.user_id('erin'))),
  '1',
  'a profile never completed is listed without a name, to unblock it'
);

-- Unblocking ------------------------------------------------------------------

select is(pg_temp.unblock('alice', 'bob'), 'done', 'a user unblocks someone');
select is(
  pg_temp.value_as('alice', format(
    'select count(*) from public.my_blocked_people() where user_id = %L',
    pg_temp.user_id('bob'))),
  '0',
  'who leaves the list'
);
select ok(not pg_temp.friends('alice', 'bob'),
  'the friendship does not come back');
select is(pg_temp.unblock('alice', 'bob'), 'done',
  'unblocking someone not blocked says nothing');
select is(pg_temp.unblock('alice', 'carol'), 'done',
  'nor does unblocking whoever blocked the user');
select is(pg_temp.blocked_by('carol'), 'Alice',
  'whose block stays');

select * from finish();

rollback;
