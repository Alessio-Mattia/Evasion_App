begin;

create extension if not exists pgtap with schema extensions;

select plan(44);

-- Fixtures --------------------------------------------------------------------
-- Alice and Bob are friends. Bob posts a sunset for everyone, a party for
-- his friends, and a street for everyone; he writes to Alice. Carol, Dave,
-- Eve and Frank see Bob's public posts.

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

-- person reports what is kept as key, of target_type, with details.
create function pg_temp.report(person text, target_type text, key text,
  details text default null)
returns text
language sql
as $$
  select pg_temp.try(person, format(
    'select public.report_content(%L, %L, %L, %L)',
    target_type, pg_temp.kept(key), 'inappropriate', details
  ));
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

-- Whether person sees the post kept as key.
create function pg_temp.sees_post(person text, key text)
returns boolean
language sql
as $$
  select pg_temp.count_as(person, format(
    'select 1 from public.posts_public where id = %L', pg_temp.kept(key)
  )) = 1;
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'eve', 'frank']) as name;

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

insert into kept (name, value)
values ('sunset', gen_random_uuid()), ('party', gen_random_uuid()),
  ('street', gen_random_uuid()),
  ('alice', pg_temp.user_id('alice')), ('bob', pg_temp.user_id('bob'));

insert into public.posts (id, author_id, image_path, caption, exact_geog,
  audience, expires_at)
select pg_temp.kept(post), pg_temp.user_id('bob'),
  pg_temp.user_id('bob')::text || '/' || post || '.jpg', caption,
  'POINT(6.5668 46.5191)', audience::public.post_audience,
  now() + interval '1 day'
from (values ('sunset', 'Coucher de soleil', 'everyone'),
  ('party', 'Soirée', 'friends'),
  ('street', 'Dans la rue', 'everyone')) as post(post, caption, audience);

select pg_temp.act_as('bob');
insert into kept
select 'conversation', public.open_private_conversation(
  pg_temp.user_id('alice'));
insert into kept
select 'message', public.send_message(pg_temp.kept('conversation'),
  'Salut Alice');
reset role;

-- Reporting -------------------------------------------------------------------

select is(
  pg_temp.report('alice', 'post', 'sunset', '  Image choquante  '),
  'done',
  'a user reports a post they see'
);
select results_eq(
  $$select reporter_id, reported_user_id, details, content->>'caption',
      status::text
    from public.reports$$,
  $$values (pg_temp.user_id('alice'), pg_temp.user_id('bob'),
      'Image choquante', 'Coucher de soleil', 'open')$$,
  'the report keeps who, whom, the trimmed details and a copy of the post'
);
select ok(
  not pg_temp.sees_post('alice', 'sunset'),
  'a reported post disappears for whoever reported it'
);
select is(
  pg_temp.count_as('alice', format(
    'select 1 from public.map_feed(46.51, 6.555, 46.53, 6.58) where id = %L',
    pg_temp.kept('sunset'))),
  0,
  'also from their map'
);
select ok(
  pg_temp.sees_post('carol', 'sunset'),
  'others still see it'
);
select is(
  pg_temp.report('alice', 'post', 'sunset'),
  'done',
  'reporting again changes nothing'
);
select is(
  (select count(*)::int from public.reports),
  1,
  'no second report'
);
select is(
  pg_temp.report('carol', 'post', 'party'),
  'error P0002',
  'a post the user cannot see cannot be reported'
);
select is(
  pg_temp.report('bob', 'post', 'street'),
  'error 23514',
  'nobody reports their own post'
);
select is(
  pg_temp.report('carol', 'post', 'street', repeat('a', 501)),
  'error 23514',
  'details have at most 500 characters'
);

-- Messages --------------------------------------------------------------------

select is(
  pg_temp.report('alice', 'message', 'message'),
  'done',
  'a user reports a message they received'
);
select is(
  pg_temp.count_as('alice', format(
    'select 1 from public.messages where id = %L', pg_temp.kept('message'))),
  0,
  'the message disappears for whoever reported it'
);
select is(
  pg_temp.count_as('bob', format(
    'select 1 from public.messages where id = %L', pg_temp.kept('message'))),
  1,
  'its sender still sees it'
);
select is(
  (select content->>'body' from public.reports where target_type = 'message'),
  'Salut Alice',
  'the report keeps a copy of the message'
);
select is(
  pg_temp.report('carol', 'message', 'message'),
  'error P0002',
  'a message of a conversation the user is not in cannot be reported'
);

-- Profiles --------------------------------------------------------------------

select is(
  pg_temp.report('alice', 'profile', 'bob'),
  'done',
  'a user reports a profile they see'
);
select is(
  pg_temp.count_as('alice',
    format('select 1 from public.get_public_profile(%L)', pg_temp.kept('bob'))),
  1,
  'a reported profile is not hidden: the app offers to block instead'
);
select is(
  pg_temp.report('alice', 'profile', 'alice'),
  'error 23514',
  'nobody reports themselves'
);

-- Hidden for everyone ---------------------------------------------------------

select pg_temp.report('alice', 'post', 'street');
select pg_temp.report('alice', 'post', 'street');
select pg_temp.report('carol', 'post', 'street');

select ok(
  pg_temp.sees_post('dave', 'street'),
  'two people reporting a post do not hide it for everyone'
);

select pg_temp.report('eve', 'post', 'street');

select ok(
  not pg_temp.sees_post('dave', 'street'),
  'the third person reporting it hides it for everyone'
);
select ok(
  pg_temp.sees_post('bob', 'street'),
  'its author still sees it'
);
select is(
  pg_temp.try('bob', 'select hidden_at from public.posts'),
  'error 42501',
  'nobody reads from the app whether a post is hidden'
);

-- Opened again after a review -------------------------------------------------

select private.reopen_post(pg_temp.kept('street'));

select ok(
  pg_temp.sees_post('dave', 'street'),
  'a post opened again is back'
);
select ok(
  not pg_temp.sees_post('eve', 'street'),
  'though not for whoever reported it'
);
select is(
  pg_temp.count_as('bob', 'select 1 from public.my_notifications()'),
  0,
  'its author was never told anything'
);
select is(
  (select string_agg(distinct status::text, ', ') from public.reports
   where target_id = pg_temp.kept('street') and reviewed_at is not null),
  'dismissed',
  'its reports are dismissed'
);

select pg_temp.report('dave', 'post', 'street');

select ok(
  (select hidden_at is null from public.posts
   where id = pg_temp.kept('street')),
  'one more report does not hide it again'
);

-- Limits ----------------------------------------------------------------------

insert into public.reports (reporter_id, target_type, target_id, reason)
select pg_temp.user_id('frank'), 'profile', gen_random_uuid(), 'spam'
from generate_series(1, 20);

select is(
  pg_temp.report('frank', 'post', 'sunset'),
  'error 54000',
  'at most 20 reports in 24 hours'
);

-- Access ----------------------------------------------------------------------

select is(
  pg_temp.try('alice', 'select * from public.reports'),
  'error 42501',
  'nobody reads reports from the app, not even their own'
);
select is(
  pg_temp.try('alice', format(
    'insert into public.reports (target_type, target_id, reason)
     values (%L, %L, %L)', 'post', pg_temp.kept('street'), 'spam')),
  'error 42501',
  'reports are only written through report_content'
);
select ok(
  not has_function_privilege('anon',
    'public.report_content(public.report_target, uuid, public.report_reason,
      text)', 'execute'),
  'signed-out users cannot report'
);

-- Retention -------------------------------------------------------------------

delete from public.posts where id = pg_temp.kept('sunset');
delete from auth.users where id = pg_temp.user_id('carol');

select results_eq(
  $$select content->>'caption', reporter_id from public.reports
    where target_id = (select value from kept where name = 'sunset')$$,
  $$values ('Coucher de soleil', pg_temp.user_id('alice'))$$,
  'the copy outlives the post'
);
select is(
  (select count(*)::int from public.reports
   where target_id = pg_temp.kept('street') and reporter_id is null),
  1,
  'a report stays after its author deleted their account, without them'
);

update public.reports set created_at = now() - interval '366 days'
where target_type = 'message';
select private.purge_old_reports();

select is(
  (select count(*)::int from public.reports where target_type = 'message'),
  0,
  'the purge deletes reports older than a year, and only them'
);
select is(
  (select schedule from cron.job where jobname = 'purge-old-reports'),
  '30 3 * * *',
  'the purge runs every day'
);

-- Taken down after a review ---------------------------------------------------

insert into public.pins (user_id, post_id)
values (pg_temp.user_id('frank'), pg_temp.kept('street'));

select private.take_down_post(pg_temp.kept('street'), 'discrimination');

select is(
  (select count(*)::int from public.posts where id = pg_temp.kept('street')),
  0,
  'a post taken down is deleted'
);
select is(
  pg_temp.count_as('bob',
    $$select 1 from public.my_notifications()
      where kind = 'post_taken_down' and reason = 'discrimination'
        and post_created_at = now() and group_title is null$$),
  1,
  'its author is told why, and which one'
);
select is(
  pg_temp.count_as('frank', 'select 1 from public.my_notifications()'),
  0,
  'whoever pinned it is told nothing'
);
select is(
  (select string_agg(distinct format('%s %s', person.name, report.status),
     ', ') from public.reports as report
   join people as person on person.id = report.reporter_id
   where report.target_id = pg_temp.kept('street')
     and person.name in ('dave', 'eve')),
  'dave actioned, eve dismissed',
  'only the reports still open are actioned'
);
select ok(
  private.wants_push(pg_temp.user_id('bob'),
    private.push_category('post_taken_down')),
  'its author is pushed too'
);

select throws_ok(
  format('select private.take_down_post(%L, %L)', pg_temp.kept('street'),
    'spam'),
  'P0002', null, 'a post already deleted cannot be taken down');
select throws_ok(
  format('select private.reopen_post(%L)', pg_temp.kept('street')),
  'P0002', null, 'nor opened again');
select is(
  pg_temp.try('alice', format('select private.take_down_post(%L, %L)',
    pg_temp.kept('party'), 'spam')),
  'error 42501',
  'the app cannot take a post down'
);
select is(
  pg_temp.try('alice', format('select private.reopen_post(%L)',
    pg_temp.kept('party'))),
  'error 42501',
  'nor open it again'
);

select * from finish();

rollback;
