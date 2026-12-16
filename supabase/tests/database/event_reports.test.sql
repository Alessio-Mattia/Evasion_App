begin;

create extension if not exists pgtap with schema extensions;

select plan(50);

-- Fixtures --------------------------------------------------------------------
-- Alice organizes a picnic, open, and a dinner on request; Eve organizes a
-- party. Bob takes part in the picnic and blocked Eve. Frank asked to come
-- to the dinner.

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

-- person reports what is kept as key, of type target.
create function pg_temp.report(person text, target text, key text)
returns text
language sql
as $$
  select pg_temp.try(person, format(
    'select public.report_content(%L, %L, %L)', target, pg_temp.kept(key),
    'dangerous'));
$$;

-- Whether person sees the event kept as key.
create function pg_temp.sees(person text, key text)
returns boolean
language sql
as $$
  select pg_temp.value_as(person, format(
    'select count(*) from public.event_details(%L)', pg_temp.kept(key)))
    = '1';
$$;

-- person joins the event kept as key.
create function pg_temp.join(person text, key text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.join_event(%L)',
    pg_temp.kept(key)));
$$;

-- The conversation of the event kept as key.
create function pg_temp.chat(key text)
returns uuid
language sql
as $$
  select id from public.conversations where group_id = pg_temp.kept(key);
$$;

-- Whether the event kept as key is hidden pending a review.
create function pg_temp.hidden(key text)
returns boolean
language sql
as $$
  select hidden_at is not null from public.groups where id = pg_temp.kept(key);
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'erin', 'frank', 'gus',
  'eve']) as name;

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

insert into public.blocks (blocker_id, blocked_id)
values (pg_temp.user_id('bob'), pg_temp.user_id('eve'));

insert into kept values
  ('alice', pg_temp.user_id('alice')),
  ('bob', pg_temp.user_id('bob')),
  ('eve', pg_temp.user_id('eve'));

-- An exact place off the centre of its zone, to tell them apart.
insert into kept
select 'picnic', pg_temp.value_as('alice', $q$select public.create_event(
  'Pique-nique', null, 'food', 'open', null, 46.51937, 6.56712, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;
insert into kept
select 'dinner', pg_temp.value_as('alice', $q$select public.create_event(
  'Dîner', null, 'food', 'on_request', null, 46.5191, 6.5668, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;
insert into kept
select 'party', pg_temp.value_as('eve', $q$select public.create_event(
  'Fête', null, 'party', 'open', null, 46.5191, 6.5668, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;

-- Before Bob arrives, an hour ago.
insert into kept
select 'before', pg_temp.value_as('alice', format(
  'select public.send_message(%L, %L)', pg_temp.chat('picnic'), 'Avant'))::uuid;
update public.messages set created_at = created_at - interval '1 hour';

select pg_temp.join('bob', 'picnic');
select pg_temp.join('frank', 'dinner');

insert into kept
select 'after', pg_temp.value_as('alice', format(
  'select public.send_message(%L, %L)', pg_temp.chat('picnic'), 'Après'))::uuid;

-- Reporting an event ----------------------------------------------------------

select is(pg_temp.report('alice', 'group', 'picnic'), 'error 23514',
  'the organizer cannot report their own event');
select is(pg_temp.report('bob', 'group', 'party'), 'error P0002',
  'nor anyone an event they cannot see');

create temp table told_before as
select count(*)::int as count from public.notifications
where user_id = pg_temp.user_id('alice');

select is(pg_temp.report('carol', 'group', 'picnic'), 'done',
  'someone who sees an event reports it');
select is(
  (select reported_user_id from public.reports
   where target_type = 'group' and target_id = pg_temp.kept('picnic')
     and reporter_id = pg_temp.user_id('carol')),
  pg_temp.user_id('alice'),
  'its organizer is the reported person'
);
select is(
  (select format('%s %s %s', content->>'title',
     round((content->>'latitude')::numeric, 5),
     round((content->>'longitude')::numeric, 5))
   from public.reports
   where target_type = 'group' and target_id = pg_temp.kept('picnic')
     and reporter_id = pg_temp.user_id('carol')),
  'Pique-nique 46.51937 6.56712',
  'the report keeps a copy, with the exact place'
);
select is(
  (select count(*)::int from public.notifications
   where user_id = pg_temp.user_id('alice')),
  (select count from told_before),
  'the organizer is not told'
);
select is(pg_temp.report('carol', 'group', 'picnic'), 'done',
  'reporting it again changes nothing');
select is(
  (select count(*)::int from public.reports
   where target_type = 'group' and target_id = pg_temp.kept('picnic')),
  1,
  'and adds no report'
);

select ok(not pg_temp.sees('carol', 'picnic'),
  'the event disappears for whoever reported it');
select is(
  pg_temp.value_as('carol', format(
    'select count(*) from public.events_in_area(46.50, 6.55, 46.53, 6.58)
     where id = %L', pg_temp.kept('picnic'))),
  '0',
  'from the map too'
);
select is(pg_temp.join('carol', 'picnic'), 'error P0002',
  'and they cannot join it');
select ok(pg_temp.sees('dave', 'picnic'), 'the others still see it');
select ok(not pg_temp.hidden('picnic'), 'one report hides it for nobody else');

select is(pg_temp.report('bob', 'group', 'picnic'), 'done',
  'a member reports it');
select ok(pg_temp.sees('bob', 'picnic'),
  'and keeps it: they take part in it');

-- Hidden at 3 reports -----------------------------------------------------------

select is(pg_temp.report('dave', 'group', 'picnic'), 'done',
  'a third person reports it');
select ok(pg_temp.hidden('picnic'),
  'reported by 3 people, it is hidden pending a review');
select ok(not pg_temp.sees('erin', 'picnic'),
  'it leaves the map for everyone else');
select is(pg_temp.join('erin', 'picnic'), 'error P0002',
  'nobody can join it any more');
select ok(pg_temp.sees('alice', 'picnic'), 'its organizer keeps it');
select is(
  pg_temp.value_as('bob', format(
    'select count(*) from public.messages where conversation_id = %L',
    pg_temp.chat('picnic'))),
  '1',
  'its members keep its chat'
);

select pg_temp.report('carol', 'group', 'dinner');
select pg_temp.report('dave', 'group', 'dinner');
select pg_temp.report('erin', 'group', 'dinner');

select ok(not pg_temp.sees('frank', 'dinner'),
  'a hidden event disappears for those who asked to come');
select is(
  pg_temp.try('alice', format('select public.accept_request(%L, %L)',
    pg_temp.kept('dinner'), pg_temp.user_id('frank'))),
  'error P0002',
  'and its organizer can no longer accept them'
);

-- Messages ----------------------------------------------------------------------

select is(pg_temp.report('bob', 'message', 'before'), 'error P0002',
  'a message sent before the user arrived cannot be reported');
select is(pg_temp.report('bob', 'message', 'after'), 'done',
  'one sent since can');

-- Profiles ----------------------------------------------------------------------

select is(pg_temp.report('bob', 'profile', 'eve'), 'done',
  'the user reports someone they blocked');
select is(
  (select content->>'display_name' from public.reports
   where target_type = 'profile' and target_id = pg_temp.user_id('eve')),
  'Eve',
  'with a copy of their profile'
);
select is(pg_temp.report('eve', 'profile', 'bob'), 'error P0002',
  'not someone who blocked them');
select is(pg_temp.report('gus', 'profile', 'alice'), 'done',
  'nor does it change reporting someone visible');
select is(
  pg_temp.try('gus', format('select public.report_content(%L, %L, %L)',
    'profile', pg_temp.user_id('gus'), 'other')),
  'error 23514',
  'nobody reports themselves'
);

-- Reviewing -----------------------------------------------------------------------

-- What person was told about the event title: "kind reason" lines.
create function pg_temp.told(person text, title text)
returns text
language sql
as $$
  select coalesce(
    pg_temp.value_as(person, format(
      'select string_agg(concat_ws('' '', kind, reason), '', '' order by kind)
       from public.my_notifications()
       where group_title = %L and kind <> ''event_request''', title)),
    'nothing');
$$;

-- How many people Alice sees in the dinner, requests included.
create function pg_temp.dinner_people()
returns text
language sql
as $$
  select pg_temp.value_as('alice', format(
    'select count(*) from public.event_members(%L)', pg_temp.kept('dinner')));
$$;

select is(pg_temp.dinner_people(), '1',
  'the organizer of a hidden event does not see its requests');
select is(pg_temp.told('alice', 'Dîner'), 'nothing',
  'and is not told that it is hidden');

select private.reopen_event(pg_temp.kept('dinner'));

select ok(pg_temp.sees('frank', 'dinner'), 'an event opened again is back');
select is(pg_temp.dinner_people(), '2', 'with its requests');
select ok(not pg_temp.sees('carol', 'dinner'),
  'though not for whoever reported it');
select is(pg_temp.told('alice', 'Dîner') || ', ' || pg_temp.told('frank', 'Dîner'),
  'nothing, nothing', 'nobody is told');
select is(
  (select string_agg(distinct status::text, ', ') from public.reports
   where target_id = pg_temp.kept('dinner') and reviewed_at is not null),
  'dismissed',
  'its reports are dismissed'
);

select pg_temp.report('gus', 'group', 'dinner');
select ok(not pg_temp.hidden('dinner'),
  'one more report does not hide it again');
select pg_temp.report('bob', 'group', 'dinner');
select pg_temp.report('eve', 'group', 'dinner');
select ok(pg_temp.hidden('dinner'), 'three new ones do');

select private.take_down_event(pg_temp.kept('dinner'), 'discrimination');

select is(
  (select count(*)::int from public.groups
   where id = pg_temp.kept('dinner')),
  0,
  'an event taken down is deleted'
);
select is(pg_temp.told('alice', 'Dîner'), 'event_taken_down discrimination',
  'its organizer is told why');
select is(pg_temp.told('frank', 'Dîner'), 'event_cancelled',
  'someone who asked to come only that it is cancelled');
select is(
  (select string_agg(status::text, ', ' order by status) from public.reports
   where target_id = pg_temp.kept('dinner')),
  'dismissed, dismissed, dismissed, actioned, actioned, actioned',
  'the new reports are actioned, the ones already dismissed stay so'
);
select is(private.push_category('event_taken_down'), 'events',
  'the organizer is pushed too');

select private.take_down_event(pg_temp.kept('picnic'), 'dangerous');
select is(pg_temp.told('bob', 'Pique-nique'), 'event_cancelled',
  'a participant is told that it is cancelled, never why');

select pg_temp.join('dave', 'party');
update public.groups
set starts_at = now() - interval '1 day 2 hours',
  ends_at = now() - interval '1 day'
where id = pg_temp.kept('party');
select private.take_down_event(pg_temp.kept('party'), 'rules');
select is(pg_temp.told('dave', 'Fête') || ', ' || pg_temp.told('eve', 'Fête'),
  'nothing, event_taken_down rules',
  'once the event is over, only its organizer is told');

select throws_ok(
  format('select private.take_down_event(%L, %L)', gen_random_uuid(), 'spam'),
  'P0002', null, 'an unknown event cannot be taken down');
select throws_ok(
  format('select private.reopen_event(%L)', gen_random_uuid()),
  'P0002', null, 'nor opened again');
select is(
  pg_temp.try('alice', format('select private.take_down_event(%L, %L)',
    gen_random_uuid(), 'spam')),
  'error 42501',
  'the app cannot take an event down'
);
select is(
  pg_temp.try('alice', format('select private.reopen_event(%L)',
    gen_random_uuid())),
  'error 42501',
  'nor open it again'
);

select * from finish();

rollback;
