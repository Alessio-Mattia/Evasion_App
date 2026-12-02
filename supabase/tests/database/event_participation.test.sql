begin;

create extension if not exists pgtap with schema extensions;

select plan(54);

-- Fixtures --------------------------------------------------------------------
-- Alice organizes a picnic, open to 3 people, and a dinner on request for 2.
-- Bob blocked Eve. Alice blocked Gina.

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

-- person joins the event kept as key: its status, or the error code.
create function pg_temp.join(person text, key text)
returns text
language plpgsql
as $$
declare
  result text;
begin
  perform pg_temp.act_as(person);
  select public.join_event(pg_temp.kept(key))::text into result;
  reset role;
  return result;
exception when others then
  reset role;
  return 'error ' || sqlstate;
end;
$$;

-- What the event kept as key looks like to person: column of event_details.
create function pg_temp.seen(person text, key text, column_name text)
returns text
language sql
as $$
  select pg_temp.value_as(person, format(
    'select %I::text from public.event_details(%L)', column_name,
    pg_temp.kept(key)));
$$;

-- The members of the event kept as key, as person sees them.
create function pg_temp.members(person text, key text)
returns text
language sql
as $$
  select coalesce(pg_temp.value_as(person, format(
    $q$select string_agg(display_name || ' ' || status, ', '
         order by display_name)
       from public.event_members(%L)$q$, pg_temp.kept(key))), 'nobody');
$$;

-- Notifications of person, as "kind title" lines, the oldest first.
create function pg_temp.notifications(person text)
returns text
language sql
as $$
  select coalesce(string_agg(kind || ' ' || group_title, ', '
      order by created_at, kind), 'none')
  from public.notifications
  where user_id = pg_temp.user_id(person);
$$;

-- Creates an event as person, kept as key.
create function pg_temp.create(person text, key text, title text,
  join_mode text, max_participants integer)
returns void
language plpgsql
as $$
declare
  new_id uuid;
begin
  perform pg_temp.act_as(person);
  select public.create_event(title, null, 'food',
      join_mode::public.group_join_mode, max_participants, 46.5191, 6.5668,
      46.5191, 6.5668,
      now() + interval '2 days')
    into new_id;
  reset role;
  insert into kept values (key, new_id);
end;
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'eve', 'frank', 'gina'])
  as name;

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
values (pg_temp.user_id('bob'), pg_temp.user_id('eve')),
  (pg_temp.user_id('alice'), pg_temp.user_id('gina'));

select pg_temp.create('alice', 'picnic', 'Pique-nique', 'open', 3);
select pg_temp.create('alice', 'dinner', 'Dîner', 'on_request', 2);

-- Open events -----------------------------------------------------------------

select is(pg_temp.join('bob', 'picnic'), 'accepted',
  'an open event is joined at once');
select is(pg_temp.join('bob', 'picnic'), 'accepted',
  'joining again changes nothing');
select is(pg_temp.join('carol', 'picnic'), 'accepted',
  'while there is room');
select is(pg_temp.join('dave', 'picnic'), 'error 54000',
  'a full event cannot be joined');
select is(pg_temp.seen('alice', 'picnic', 'participant_count'), '3',
  'the participants are counted, organizer included');
select is(pg_temp.seen('bob', 'picnic', 'is_exact_place'), 'true',
  'members see the exact place');
select is(pg_temp.join('gina', 'picnic'), 'error P0002',
  'nobody joins the event of someone who blocked them');

-- Requests --------------------------------------------------------------------

select is(pg_temp.join('dave', 'dinner'), 'pending',
  'an event on request waits for the organizer');
select is(pg_temp.notifications('alice'), 'event_request Dîner',
  'the organizer is told');

select pg_temp.try('dave', format('select public.leave_event(%L)',
  pg_temp.kept('dinner')));
select pg_temp.join('dave', 'dinner');

select is(pg_temp.notifications('alice'), 'event_request Dîner',
  'asking again before the organizer read it does not tell them again');
select is(pg_temp.seen('dave', 'dinner', 'is_exact_place'), 'false',
  'a pending request does not show the exact place');
select is(pg_temp.members('alice', 'dinner'), 'Alice accepted, Dave pending',
  'the organizer sees the requests');
select is(pg_temp.members('frank', 'dinner'), 'nobody',
  'only members see the members');
select is(
  pg_temp.try('bob', format('select public.accept_request(%L, %L)',
    pg_temp.kept('dinner'), pg_temp.user_id('dave'))),
  'error P0002',
  'only the organizer accepts'
);
select is(
  pg_temp.try('alice', format('select public.accept_request(%L, %L)',
    pg_temp.kept('dinner'), pg_temp.user_id('dave'))),
  'done',
  'the organizer accepts a request'
);
select is(pg_temp.notifications('dave'), 'event_accepted Dîner',
  'the requester is told');
select is(pg_temp.members('dave', 'dinner'), 'Alice accepted, Dave accepted',
  'an accepted member sees the members');

select pg_temp.join('frank', 'dinner');

select is(
  pg_temp.try('alice', format('select public.accept_request(%L, %L)',
    pg_temp.kept('dinner'), pg_temp.user_id('frank'))),
  'error 54000',
  'a request cannot be accepted once full'
);
select is(
  pg_temp.try('alice', format('select public.refuse_request(%L, %L)',
    pg_temp.kept('dinner'), pg_temp.user_id('frank'))),
  'done',
  'the organizer refuses a request'
);
select is(pg_temp.notifications('frank'), 'none',
  'a refusal is not told');
select is(
  pg_temp.try('alice', format('select public.refuse_request(%L, %L)',
    pg_temp.kept('dinner'), pg_temp.user_id('frank'))),
  'error P0002',
  'there is no request to refuse anymore'
);
select is(pg_temp.join('frank', 'dinner'), 'error P0002',
  'someone refused cannot ask again, and is not told why');

-- Removing and leaving --------------------------------------------------------

select is(
  pg_temp.try('alice', format('select public.remove_member(%L, %L)',
    pg_temp.kept('picnic'), pg_temp.user_id('carol'))),
  'done',
  'the organizer removes a member'
);
select is(pg_temp.notifications('carol'), 'event_removed Pique-nique',
  'who is told neutrally');
select is(pg_temp.join('carol', 'picnic'), 'error P0002',
  'someone removed cannot join again, and is not told why');
select is(
  pg_temp.try('alice', format('select public.remove_member(%L, %L)',
    pg_temp.kept('picnic'), pg_temp.user_id('alice'))),
  'error P0002',
  'the organizer does not remove themselves'
);
select is(
  pg_temp.try('carol', format('select public.leave_event(%L)',
    pg_temp.kept('picnic'))),
  'done',
  'leaving an event one is not in does nothing'
);

-- Blocks inside an event ------------------------------------------------------

select is(pg_temp.join('eve', 'picnic'), 'accepted',
  'Eve joins, though Bob blocked her');
select is(pg_temp.seen('bob', 'picnic', 'has_blocked_participant'), 'true',
  'Bob is warned that someone he blocked takes part');
select is(pg_temp.seen('eve', 'picnic', 'has_blocked_participant'), 'false',
  'Eve never learns that Bob blocked her');
select is(pg_temp.members('bob', 'picnic'),
  'Alice accepted, Bob accepted, Eve accepted',
  'inside the event, members see each other, blocks aside');
select is(pg_temp.notifications('bob'),
  'event_blocked_member_joined Pique-nique',
  'Bob, already a member, is told that someone he blocked joined');
select is(pg_temp.notifications('eve'), 'none',
  'Eve is told nothing');
select is(
  pg_temp.value_as('bob',
    $$select count(*) from public.my_notifications()
      where kind = 'event_blocked_member_joined' and user_id is null
        and display_name is null$$),
  '1',
  'the app reads it, without a person'
);

-- A brunch on request by Dave. Frank blocked Eve too.
delete from public.notifications;
insert into public.blocks (blocker_id, blocked_id)
values (pg_temp.user_id('frank'), pg_temp.user_id('eve'));
select pg_temp.create('dave', 'brunch', 'Brunch', 'on_request', null);

select pg_temp.join('bob', 'brunch');
select pg_temp.try('dave', format('select public.accept_request(%L, %L)',
  pg_temp.kept('brunch'), pg_temp.user_id('bob')));
-- Frank asked an hour ago, before Eve.
select pg_temp.join('frank', 'brunch');
update public.group_members set joined_at = now() - interval '1 hour'
where user_id = pg_temp.user_id('frank') and group_id = pg_temp.kept('brunch');
select pg_temp.join('eve', 'brunch');
select pg_temp.try('dave', format('select public.accept_request(%L, %L)',
  pg_temp.kept('brunch'), pg_temp.user_id('eve')));

select is(pg_temp.notifications('bob'),
  'event_accepted Brunch, event_blocked_member_joined Brunch',
  'a member is told when someone they blocked is accepted');
select is(pg_temp.notifications('eve'), 'event_accepted Brunch',
  'the person accepted learns nothing about blocks');
select is(pg_temp.notifications('frank'), 'none',
  'a pending requester is not told yet');

select pg_temp.try('dave', format('select public.accept_request(%L, %L)',
  pg_temp.kept('brunch'), pg_temp.user_id('frank')));

select is(pg_temp.notifications('frank'),
  'event_accepted Brunch, event_blocked_member_joined Brunch',
  'accepted, Frank is told that someone he blocked joined while he waited');

delete from public.notifications;

-- Changes ---------------------------------------------------------------------

select pg_temp.try('alice', format(
  'select public.update_event(%L, %L, null, %L, %L, 3, 46.5191, 6.5668,
     46.5191, 6.5668, (select starts_at from public.event_details(%L)))',
  pg_temp.kept('picnic'), 'Grand pique-nique', 'food', 'open',
  pg_temp.kept('picnic')));

select is(pg_temp.notifications('bob'), 'none',
  'a new title is not told');

select pg_temp.try('alice', format(
  'select public.update_event(%L, %L, null, %L, %L, 3, 46.5191, 6.5668,
     46.5191, 6.5668, now() + interval %L)',
  pg_temp.kept('picnic'), 'Grand pique-nique', 'food', 'open', '3 days'));

select is(pg_temp.notifications('bob'), 'event_changed Grand pique-nique',
  'a new date is told to the members');

select pg_temp.try('alice', format('select public.cancel_event(%L)',
  pg_temp.kept('dinner')));

select results_eq(
  $$select kind, group_title, group_id from public.notifications
    where user_id = pg_temp.user_id('dave') and kind = 'event_cancelled'$$,
  $$values ('event_cancelled', 'Dîner', null::uuid)$$,
  'a cancellation is told, with the title of the deleted event'
);
select is(
  pg_temp.value_as('dave',
    $$select group_title from public.my_notifications()
      where kind = 'event_cancelled'$$),
  'Dîner',
  'the app reads the title with the notification'
);

-- Handing over ----------------------------------------------------------------

-- Everything here happens at the same time: Bob arrived first.
update public.group_members set joined_at = now() - interval '1 hour'
where user_id = pg_temp.user_id('bob');

select pg_temp.try('alice', format('select public.leave_event(%L)',
  pg_temp.kept('picnic')));

select is(
  (select organizer_id from public.groups where id = pg_temp.kept('picnic')),
  pg_temp.user_id('bob'),
  'an organizer who leaves hands over to the member who arrived first'
);
select is(pg_temp.seen('bob', 'picnic', 'my_role'), 'organizer',
  'who organizes it from now on');
select is(
  (select group_title from public.notifications
   where user_id = pg_temp.user_id('bob') and kind = 'event_handed_over'),
  'Grand pique-nique',
  'and is told'
);
select is(pg_temp.seen('eve', 'picnic', 'my_status'), 'accepted',
  'a member keeps the event, though its new organizer blocked them');
select is(pg_temp.join('eve', 'picnic'), 'accepted',
  'and still stands in it');

select pg_temp.try('bob', format(
  'select public.update_event(%L, %L, null, %L, %L, 3, 46.5191, 6.5668,
     46.5191, 6.5668, now() + interval %L)',
  pg_temp.kept('picnic'), 'Grand pique-nique', 'food', 'open', '4 days'));

select is(
  pg_temp.value_as('eve',
    $$select count(*) from public.my_notifications()
      where kind = 'event_changed' and display_name is null$$),
  '1',
  'a change by an organizer hidden elsewhere is read, without the person'
);

select pg_temp.create('frank', 'alone', 'Seul', 'open', null);
select pg_temp.try('frank', format('select public.leave_event(%L)',
  pg_temp.kept('alone')));

select is(
  (select count(*)::int from public.groups where id = pg_temp.kept('alone')),
  0,
  'an organizer alone who leaves deletes the event'
);

select pg_temp.create('carol', 'tea', 'Thé', 'open', null);
select pg_temp.join('dave', 'tea');
delete from auth.users where id = pg_temp.user_id('carol');

select is(
  (select organizer_id from public.groups where id = pg_temp.kept('tea')),
  pg_temp.user_id('dave'),
  'deleting an account hands its events over'
);
select is(
  (select group_title from public.notifications
   where user_id = pg_temp.user_id('dave') and kind = 'event_handed_over'),
  'Thé',
  'to someone who is told'
);

-- Time ------------------------------------------------------------------------

update public.groups set starts_at = now() - interval '1 hour',
  ends_at = now() + interval '1 hour'
where id = pg_temp.kept('tea');

select is(pg_temp.join('frank', 'tea'), 'accepted',
  'an event that has started can be joined until its end');

update public.groups set starts_at = now() - interval '3 hours',
  ends_at = now() - interval '1 hour'
where id = pg_temp.kept('tea');

select is(pg_temp.join('gina', 'tea'), 'error P0002',
  'an event over cannot be joined');

select ok(
  not has_function_privilege('anon', 'public.join_event(uuid)', 'execute'),
  'signed-out users cannot join'
);

select * from finish();

rollback;
