begin;

create extension if not exists pgtap with schema extensions;

select plan(73);

-- Fixtures --------------------------------------------------------------------
-- Alice is friends with Bob, Carol, Dave, Frank and 50 others; Erin is
-- nobody's friend. Dave blocked Bob; Bob blocked Frank.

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

-- The ids of people, as an SQL array literal.
create function pg_temp.ids(names text[])
returns text
language sql
as $$
  select format('%L::uuid[]', coalesce(array_agg(pg_temp.user_id(name)),
    '{}')::text)
  from unnest(names) as name;
$$;

-- person creates a group named title, inviting names.
create function pg_temp.create_group(person text, title text, names text[])
returns text
language sql
as $$
  select pg_temp.try(person, format(
    'select public.create_private_group(%L, %s)', title, pg_temp.ids(names)));
$$;

-- person invites names to the group kept as key.
create function pg_temp.invite(person text, key text, names text[])
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.invite_to_group(%L, %s)',
    pg_temp.kept(key), pg_temp.ids(names)));
$$;

-- person accepts, or declines, the invitation to the group kept as key.
create function pg_temp.respond(person text, key text, accept boolean)
returns text
language sql
as $$
  select pg_temp.try(person, format(
    'select public.respond_to_invitation(%L, %L)', pg_temp.kept(key),
    accept));
$$;

-- The status of person in the group kept as key, or 'none'.
create function pg_temp.status(person text, key text)
returns text
language sql
as $$
  select coalesce((
    select status::text from public.group_members
    where group_id = pg_temp.kept(key) and user_id = pg_temp.user_id(person)
  ), 'none');
$$;

-- How many notifications of kind person has about the group kept as key.
create function pg_temp.told(person text, kind text, key text)
returns integer
language sql
as $$
  select count(*)::integer from public.notifications as notification
  where notification.user_id = pg_temp.user_id(person)
    and notification.kind = told.kind
    and notification.group_title is not null
    and (key is null or notification.group_id = pg_temp.kept(key));
$$;

-- Everyone in a group arrived a minute earlier: arrivals keep their order.
create function pg_temp.tick()
returns void
language sql
as $$
  update public.group_members set joined_at = joined_at - interval '1 minute';
$$;

-- The conversation of the group kept as key.
create function pg_temp.chat(key text)
returns uuid
language sql
as $$
  select id from public.conversations where group_id = pg_temp.kept(key);
$$;

-- The messages of the group kept as key that person reads, as one line.
create function pg_temp.read(person text, key text)
returns text
language sql
as $$
  select coalesce(pg_temp.value_as(person, format(
    $q$select string_agg(body, ', ' order by created_at, body)
       from public.messages where conversation_id = %L$q$,
    pg_temp.chat(key))), 'nothing');
$$;

-- person writes body in the group kept as key.
create function pg_temp.send(person text, key text, body text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.send_message(%L, %L)',
    pg_temp.chat(key), body));
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'erin', 'frank'])
  as name
union all
select 'friend' || n, gen_random_uuid() from generate_series(1, 50) as n;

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
select least(pg_temp.user_id('alice'), id),
  greatest(pg_temp.user_id('alice'), id)
from people
where name not in ('alice', 'erin');

insert into public.blocks (blocker_id, blocked_id) values
  (pg_temp.user_id('dave'), pg_temp.user_id('bob')),
  (pg_temp.user_id('bob'), pg_temp.user_id('frank'));

-- Creating --------------------------------------------------------------------

select is(pg_temp.create_group('alice', E' \n ', '{}'), 'error 23514',
  'a group needs a name');
select is(pg_temp.create_group('alice', repeat('a', 61), '{}'),
  'error 23514', 'of at most 60 characters');
select is(pg_temp.create_group('alice', 'Révisions', '{bob,erin}'),
  'error 42501', 'only friends are invited');
select is(
  (select count(*)::integer from public.groups where kind = 'private'),
  0,
  'and then nothing is created'
);

insert into kept
select 'study', pg_temp.value_as('alice', format(
  'select public.create_private_group(%L, %s)', '  Révisions  ',
  pg_temp.ids('{bob,carol,bob,alice}')))::uuid;

select is(
  (select title from public.groups where id = pg_temp.kept('study')),
  'Révisions',
  'a friend creates a group, its name trimmed'
);
select is(pg_temp.status('alice', 'study'), 'accepted',
  'and is in it');
select is(
  (select role::text from public.group_members
   where group_id = pg_temp.kept('study')
     and user_id = pg_temp.user_id('alice')),
  'organizer',
  'as its admin'
);
select is(
  pg_temp.status('bob', 'study') || ' ' || pg_temp.status('carol', 'study'),
  'pending pending',
  'the friends are invited, once each'
);
select is(pg_temp.told('bob', 'group_invited', 'study'), 1,
  'and told');
select is(
  pg_temp.value_as('bob', $q$select display_name from public.my_notifications()
    where kind = 'group_invited'$q$),
  'Alice',
  'by the admin'
);
select is(
  pg_temp.value_as('bob', $q$select format('%s %s %s %s', title, admin_name,
    my_status, coalesce(conversation_id::text, 'no chat'))
    from public.my_groups()$q$),
  'Révisions Alice pending no chat',
  'the invitation shows in the groups, without the chat'
);
select is(
  pg_temp.value_as('carol', 'select count(*) from public.my_groups()'),
  '1',
  'for everyone invited'
);

-- An invitation ------------------------------------------------------------------

select is(pg_temp.send('alice', 'study', 'Bonjour'), 'done',
  'the admin writes in the chat');
-- Said an hour ago, the admin there already.
update public.messages set created_at = created_at - interval '1 hour';
update public.conversation_members
set joined_at = joined_at - interval '1 hour',
  last_read_at = last_read_at - interval '1 hour';

select is(pg_temp.read('bob', 'study'), 'nothing',
  'someone invited does not read it');
select is(pg_temp.send('bob', 'study', 'Coucou'), 'error 42501',
  'nor writes in it');
select is(
  pg_temp.value_as('bob', format(
    'select count(*) from public.group_members(%L)', pg_temp.kept('study'))),
  '0',
  'nor sees the members'
);

select pg_temp.tick();
select is(pg_temp.respond('bob', 'study', true), 'done',
  'they accept');
select is(
  pg_temp.value_as('bob', $q$select format('%s %s', my_status,
    conversation_id is not null) from public.my_groups()$q$),
  'accepted t',
  'and get the chat'
);
select is(pg_temp.read('bob', 'study'), 'nothing',
  'without what was said before they arrived');
select is(pg_temp.send('bob', 'study', 'Salut'), 'done', 'they write');
select is(pg_temp.read('alice', 'study'), 'Bonjour, Salut',
  'and the others read it');
select is(pg_temp.respond('bob', 'study', true), 'error P0002',
  'an invitation is answered once');

select is(pg_temp.respond('carol', 'study', false), 'done',
  'someone invited declines');
select is(pg_temp.status('carol', 'study'), 'none', 'and is out');
select is(
  (select count(*)::integer from public.notifications
   where user_id = pg_temp.user_id('alice')),
  0,
  'the admin is not told'
);
select is(pg_temp.invite('alice', 'study', '{carol}'), 'done',
  'and can invite them again');
select is(pg_temp.status('carol', 'study'), 'pending', 'they are invited');
select is(pg_temp.told('carol', 'group_invited', 'study'), 1,
  'but not told again while the first invitation is unread');

-- Inviting ----------------------------------------------------------------------

select is(pg_temp.invite('bob', 'study', '{dave}'), 'error P0002',
  'only the admin invites');
select is(pg_temp.invite('alice', 'study', '{erin}'), 'error 42501',
  'only their friends');
select is(pg_temp.invite('alice', 'study', '{dave,frank}'), 'done',
  'the admin invites more friends');

select is(
  pg_temp.value_as('dave', 'select has_blocked_member from public.my_groups()'),
  'true',
  'an invitation warns when someone the user blocked is a member'
);
select is(
  pg_temp.value_as('frank', 'select has_blocked_member from public.my_groups()'),
  'false',
  'never when someone blocked the user'
);

select pg_temp.tick();
select pg_temp.respond('dave', 'study', true);
select pg_temp.tick();
select is(pg_temp.told('bob', 'group_blocked_member_joined', 'study'), 0,
  'whoever was blocked learns nothing');
select pg_temp.respond('frank', 'study', true);
select pg_temp.tick();
select is(pg_temp.told('bob', 'group_blocked_member_joined', 'study'), 1,
  'whoever blocked the newcomer is told');
select is(
  pg_temp.value_as('bob', $q$select count(*) from public.my_notifications()
    where kind = 'group_blocked_member_joined'$q$),
  '1',
  'and sees it'
);

select is(
  pg_temp.value_as('bob', format(
    'select string_agg(display_name, %L) from public.group_members(%L)', ' ',
    pg_temp.kept('study'))),
  'Alice Bob Dave Frank',
  'members see each other, the admin first, blocks or not'
);
select is(
  pg_temp.value_as('alice', format(
    'select count(*) from public.group_members(%L) where status = %L',
    pg_temp.kept('study'), 'pending')),
  '1',
  'the admin also sees the invitations'
);
select is(
  pg_temp.value_as('bob', $q$select format('%s %s', group_kind, group_title)
    from public.my_conversations() where kind = 'group'$q$),
  'private Révisions',
  'the chat shows among the conversations, as a group'
);

select pg_temp.send('bob', 'study', 'On révise ?');
-- Everything in a test happens at the same now(): said a second later.
update public.messages set created_at = created_at + interval '1 second'
where body = 'On révise ?';
select is(
  pg_temp.value_as('dave', $q$select format('%s %s',
      last_message_sender_name, last_message_body)
    from public.my_conversations() where kind = 'group'$q$),
  'Bob On révise ?',
  'the list names who wrote last, even someone the user blocked'
);

-- Limits -------------------------------------------------------------------------

select is(
  pg_temp.create_group('alice', 'Grand groupe',
    (select array_agg(name) from people where name like 'friend%')),
  'error 54000',
  'a group has at most 50 members'
);
insert into kept
select 'big', pg_temp.value_as('alice', format(
  'select public.create_private_group(%L, %s)', 'Grand groupe',
  pg_temp.ids((select array_agg(name) from people
    where name like 'friend%' and name <> 'friend50'))))::uuid;
select is(
  (select count(*)::integer from public.group_members
   where group_id = pg_temp.kept('big')),
  50,
  'invitations included'
);
select is(pg_temp.invite('alice', 'big', '{friend50}'), 'error 54000',
  'and no more can be invited');

select pg_temp.create_group('alice', 'Groupe ' || n, '{}')
from generate_series(3, 20) as n;
select is(
  (select count(*)::integer from public.groups
   where kind = 'private' and organizer_id = pg_temp.user_id('alice')),
  20,
  'someone is the admin of 20 groups'
);
select is(pg_temp.create_group('alice', 'Un de trop', '{}'), 'error 54000',
  'and no more');
select is(pg_temp.create_group('bob', 'Le mien', '{}'), 'done',
  'others still create theirs');

-- The admin --------------------------------------------------------------------

select is(
  pg_temp.try('bob', format('select public.rename_group(%L, %L)',
    pg_temp.kept('study'), 'Partiels')),
  'error P0002',
  'only the admin renames the group'
);
select is(
  pg_temp.try('alice', format('select public.rename_group(%L, %L)',
    pg_temp.kept('study'), ' ')),
  'error 23514',
  'never without a name'
);
select is(
  pg_temp.try('alice', format('select public.rename_group(%L, %L)',
    pg_temp.kept('study'), 'Partiels')),
  'done',
  'the admin renames it'
);

select is(
  pg_temp.try('alice', format('select public.remove_group_member(%L, %L)',
    pg_temp.kept('study'), pg_temp.user_id('dave'))),
  'done',
  'the admin removes a member'
);
select is(pg_temp.told('dave', 'group_removed', 'study'), 1,
  'who is told');
select is(pg_temp.read('dave', 'study'), 'nothing',
  'and loses the chat');
select is(
  pg_temp.try('alice', format('select public.remove_group_member(%L, %L)',
    pg_temp.kept('study'), pg_temp.user_id('carol'))),
  'done',
  'the admin cancels an invitation'
);
select is(pg_temp.told('carol', 'group_removed', null), 0,
  'which is not told');
select is(
  pg_temp.try('alice', format('select public.remove_group_member(%L, %L)',
    pg_temp.kept('study'), pg_temp.user_id('alice'))),
  'error P0002',
  'the admin does not remove themselves'
);
select is(pg_temp.invite('alice', 'study', '{dave}'), 'done',
  'someone removed can be invited again');
select is(pg_temp.told('dave', 'group_invited', 'study'), 1,
  'and is not told again while the first invitation is unread');

update public.notifications set read_at = now()
where user_id = pg_temp.user_id('carol') and kind = 'group_invited';
select pg_temp.invite('alice', 'study', '{carol}');
select is(pg_temp.told('carol', 'group_invited', 'study'), 2,
  'once read, a new invitation is told');

-- Not an event -------------------------------------------------------------------

select is(pg_temp.try('erin', format('select public.join_event(%L)',
    pg_temp.kept('study'))), 'error P0002',
  'a group cannot be joined as an event');
select is(pg_temp.try('alice', format('select public.cancel_event(%L)',
    pg_temp.kept('study'))), 'error P0002',
  'nor cancelled as one');
select is(
  pg_temp.value_as('alice', format(
    'select count(*) from public.event_members(%L)', pg_temp.kept('study'))),
  '0',
  'nor are its members listed as those of an event'
);
select pg_temp.try('frank', format('select public.leave_event(%L)',
  pg_temp.kept('study')));
select is(pg_temp.status('frank', 'study'), 'accepted',
  'nor is it left as one');
select is(
  pg_temp.try('bob', format('select public.report_content(%L, %L, %L)',
    'group', pg_temp.kept('study'), 'other')),
  'error P0002',
  'nor reported as one'
);
select private.purge_old_events();
select ok(exists (select 1 from public.groups where id = pg_temp.kept('study')),
  'a group has no end');

-- Leaving --------------------------------------------------------------------------

delete from public.friendships
where pg_temp.user_id('bob') in (user_a, user_b);
select is(pg_temp.status('bob', 'study'), 'accepted',
  'no longer friends with the admin, a member stays');

select is(pg_temp.try('bob', format('select public.leave_group(%L)',
    pg_temp.kept('study'))), 'done', 'a member leaves');
select is(pg_temp.status('bob', 'study'), 'none', 'and is out');
select is(
  pg_temp.value_as('alice', $q$select format('%s %s',
      last_message_sender_id = pg_temp.user_id('bob'),
      coalesce(last_message_sender_name, 'no name'))
    from public.my_conversations() where kind = 'group'$q$),
  't no name',
  'their last message keeps its sender, no longer named'
);

select pg_temp.try('alice', format('select public.leave_group(%L)',
  pg_temp.kept('study')));
select is(
  (select organizer_id from public.groups where id = pg_temp.kept('study')),
  pg_temp.user_id('frank'),
  'the admin who leaves hands it over to the member who arrived first'
);
select is(pg_temp.told('frank', 'group_handed_over', 'study'), 1,
  'who is told');

insert into public.friendships (user_a, user_b)
select least(pg_temp.user_id('frank'), pg_temp.user_id('carol')),
  greatest(pg_temp.user_id('frank'), pg_temp.user_id('carol'));
select pg_temp.try('frank', format('select public.remove_group_member(%L, %L)',
  pg_temp.kept('study'), pg_temp.user_id('carol')));
select is(pg_temp.invite('frank', 'study', '{carol}'), 'done',
  'the new admin invites again');
select is(pg_temp.told('carol', 'group_invited', 'study'), 2,
  'someone with an unread invitation, who is not told again');

select pg_temp.try('frank', format('select public.leave_group(%L)',
  pg_temp.kept('study')));
select ok(
  not exists (select 1 from public.groups where id = pg_temp.kept('study')),
  'alone, the admin who leaves deletes the group'
);

select * from finish();

rollback;
