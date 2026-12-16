begin;

create extension if not exists pgtap with schema extensions;

select plan(27);

-- Fixtures --------------------------------------------------------------------
-- Alice is friends with Bob, Carol and Dave. Alice has two phones, Bob,
-- Carol and Dave one each, Erin none.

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

-- The value of sql, run as person, as a uuid.
create function pg_temp.id_as(person text, sql text)
returns uuid
language plpgsql
as $$
declare
  result uuid;
begin
  perform pg_temp.act_as(person);
  execute sql into result;
  reset role;
  return result;
end;
$$;

-- A notification of kind for person, about other and the group title.
create function pg_temp.notify(person text, kind text, other text,
  title text default null)
returns uuid
language sql
as $$
  insert into public.notifications (user_id, kind, other_user_id,
    group_title)
  values (pg_temp.user_id(person), kind, pg_temp.user_id(other), title)
  returning id;
$$;

-- The devices told about notification, with the other person's name.
create function pg_temp.told(notification uuid)
returns text
language sql
as $$
  select coalesce(string_agg(
      token || ' ' || coalesce(other_name, '(no name)')
        || coalesce(' ' || group_title, ''),
      ', ' order by token),
    'nobody')
  from public.push_for_notification(notification);
$$;

-- person writes body in the conversation kept as key; returns the message.
create function pg_temp.send(person text, key text, body text)
returns uuid
language sql
as $$
  select pg_temp.id_as(person, format(
    'select public.send_message(%L, %L)', pg_temp.kept(key), body));
$$;

-- The devices told about message, with what they say.
create function pg_temp.pushed(message uuid)
returns text
language sql
as $$
  select coalesce(string_agg(
      token || ' ' || sender_name || coalesce(' in ' || group_title, '')
        || ': ' || body,
      ', ' order by token),
    'nobody')
  from public.push_for_message(message);
$$;

-- Nobody was pushed about any conversation, and everyone read an hour ago.
create function pg_temp.fresh()
returns void
language sql
as $$
  update public.conversation_members
  set last_pushed_at = null, last_read_at = now() - interval '1 hour';
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'erin']) as name;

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
where name in ('bob', 'carol', 'dave');

select pg_temp.try('alice', $$select public.register_push_token('a1', 'android')$$);
select pg_temp.try('alice', $$select public.register_push_token('a2', 'ios')$$);
select pg_temp.try('bob', $$select public.register_push_token('b1', 'ios')$$);
select pg_temp.try('carol', $$select public.register_push_token('c1', 'ios')$$);
select pg_temp.try('dave', $$select public.register_push_token('d1', 'ios')$$);

-- Notifications -----------------------------------------------------------------

select is(pg_temp.told(pg_temp.notify('alice', 'match', 'bob')),
  'a1 Bob, a2 Bob',
  'a match is pushed to every device of the user, with the name');
select is(pg_temp.told(pg_temp.notify('alice', 'match_cancelled', 'bob')),
  'nobody',
  'a cancelled match stays in the app');
select is(
  pg_temp.told(pg_temp.notify('alice', 'event_changed', 'bob', 'Dîner')),
  'a1 Bob Dîner, a2 Bob Dîner',
  'a change of an event is pushed, with its title'
);
select is(
  pg_temp.told(pg_temp.notify('alice', 'event_removed', 'bob', 'Dîner')),
  'nobody',
  'being removed from an event stays in the app'
);
select is(pg_temp.told(pg_temp.notify('erin', 'match', 'bob')), 'nobody',
  'nothing for a user without a device');

insert into kept values ('read', pg_temp.notify('alice', 'match', 'bob'));
update public.notifications set read_at = now()
where id = pg_temp.kept('read');
select is(pg_temp.told(pg_temp.kept('read')), 'nobody',
  'nor for a notification already read');

update public.user_settings set notification_prefs = '{"matches": false}'
where user_id = pg_temp.user_id('alice');
select is(pg_temp.told(pg_temp.notify('alice', 'match', 'bob')), 'nobody',
  'nor for a category turned off');
select is(
  pg_temp.told(pg_temp.notify('alice', 'event_accepted', 'bob', 'Dîner')),
  'a1 Bob Dîner, a2 Bob Dîner',
  'which leaves the others'
);
update public.user_settings set notification_prefs = '{}';

insert into public.blocks (blocker_id, blocked_id)
values (pg_temp.user_id('alice'), pg_temp.user_id('erin'));
select is(
  pg_temp.told(pg_temp.notify('alice', 'event_request', 'erin', 'Dîner')),
  'a1 (no name) Dîner, a2 (no name) Dîner',
  'about an event, someone blocked is not named'
);
select is(pg_temp.told(pg_temp.notify('alice', 'match', 'erin')), 'nobody',
  'and a match with them is never pushed');
delete from public.blocks;

select private.suspend_user(pg_temp.user_id('alice'), interval '1 day',
  'Spam');
select is(pg_temp.told(pg_temp.notify('alice', 'match', 'bob')), 'nobody',
  'nobody suspended is pushed');
select private.lift_suspension(pg_temp.user_id('alice'));

-- Private messages --------------------------------------------------------------

insert into kept values ('alice-bob', pg_temp.id_as('alice', format(
  'select public.open_private_conversation(%L)', pg_temp.user_id('bob'))));
select pg_temp.fresh();

select is(pg_temp.pushed(pg_temp.send('alice', 'alice-bob', 'Salut !')),
  'b1 Alice: Salut !',
  'a message is pushed to the other one, with its text');
select is(pg_temp.pushed(pg_temp.send('alice', 'alice-bob', 'Tu es là ?')),
  'nobody',
  'not again within a minute while unread');

update public.conversation_members set last_read_at = now()
where user_id = pg_temp.user_id('bob');
select is(pg_temp.pushed(pg_temp.send('alice', 'alice-bob', 'Ce soir ?')),
  'b1 Alice: Ce soir ?',
  'again once read');

update public.conversation_members
set last_pushed_at = now() - interval '2 minutes',
  last_read_at = now() - interval '1 hour';
select is(pg_temp.pushed(pg_temp.send('alice', 'alice-bob', 'Allô ?')),
  'b1 Alice: Allô ?',
  'or a minute later');

select pg_temp.fresh();
insert into kept values ('deleted', pg_temp.send('alice', 'alice-bob', 'Oups'));
select pg_temp.try('alice', format('select public.delete_message(%L)',
  pg_temp.kept('deleted')));
select is(pg_temp.pushed(pg_temp.kept('deleted')), 'nobody',
  'a deleted message is not pushed');

select pg_temp.fresh();
update public.user_settings set notification_prefs = '{"messages": false}'
where user_id = pg_temp.user_id('bob');
select is(pg_temp.pushed(pg_temp.send('alice', 'alice-bob', 'Hé')), 'nobody',
  'nor to someone who turned messages off');
update public.user_settings set notification_prefs = '{}';

select pg_temp.fresh();
insert into kept values ('before', pg_temp.send('alice', 'alice-bob', 'Bon'));
select private.suspend_user(pg_temp.user_id('alice'), interval '1 day',
  'Spam');
select is(pg_temp.pushed(pg_temp.kept('before')), 'nobody',
  'nor from someone suspended');
select private.lift_suspension(pg_temp.user_id('alice'));

-- Groups ------------------------------------------------------------------------

insert into kept values ('study', pg_temp.id_as('alice', format(
  'select public.create_private_group(%L, %L)', 'Révisions',
  array[pg_temp.user_id('bob'), pg_temp.user_id('carol'),
    pg_temp.user_id('dave')])));
select pg_temp.try(name, format('select public.respond_to_invitation(%L, true)',
  pg_temp.kept('study')))
from unnest(array['bob', 'carol', 'dave']) as name;
insert into kept
select 'study chat', id from public.conversations
where group_id = pg_temp.kept('study');
select pg_temp.fresh();

select is(pg_temp.pushed(pg_temp.send('bob', 'study chat', 'On révise ?')),
  'a1 Bob in Révisions: On révise ?, a2 Bob in Révisions: On révise ?, '
    || 'c1 Bob in Révisions: On révise ?, d1 Bob in Révisions: On révise ?',
  'a message of a group is pushed to every other member, with the group');
select is(
  (select format('%s %s', conversation_kind, group_kind)
   from public.push_for_message(pg_temp.send('carol', 'study chat', 'Oui'))
   limit 1),
  'group private',
  'as a group'
);

select pg_temp.fresh();
insert into public.blocks (blocker_id, blocked_id)
values (pg_temp.user_id('carol'), pg_temp.user_id('bob'));
select is(pg_temp.pushed(pg_temp.send('bob', 'study chat', 'Coucou')),
  'a1 Bob in Révisions: Coucou, a2 Bob in Révisions: Coucou, '
    || 'd1 Bob in Révisions: Coucou',
  'never from someone the member blocked'
);
delete from public.blocks;

select pg_temp.fresh();
insert into public.blocks (blocker_id, blocked_id)
values (pg_temp.user_id('bob'), pg_temp.user_id('carol'));
select is(pg_temp.pushed(pg_temp.send('bob', 'study chat', 'Et toi ?')),
  'a1 Bob in Révisions: Et toi ?, a2 Bob in Révisions: Et toi ?, '
    || 'c1 Bob in Révisions: Et toi ?, d1 Bob in Révisions: Et toi ?',
  'but from someone who blocked the member, who would notice otherwise'
);
delete from public.blocks;

-- Devices FCM no longer knows -----------------------------------------------------

select public.forget_push_tokens(array['a2', 'unknown']);
select is(
  (select string_agg(token, ', ' order by token) from public.push_tokens
   where user_id = pg_temp.user_id('alice')),
  'a1',
  'devices FCM no longer knows are forgotten'
);

-- Access --------------------------------------------------------------------------

select is(
  pg_temp.try('alice', format('select public.push_for_message(%L)',
    pg_temp.kept('before'))),
  'error 42501',
  'the app never reads what is pushed'
);
select is(
  pg_temp.try('alice', format('select public.push_for_notification(%L)',
    gen_random_uuid())),
  'error 42501',
  'about notifications either'
);
select is(
  pg_temp.try('alice', $$select public.forget_push_tokens(array['b1'])$$),
  'error 42501',
  'nor forgets devices'
);

-- Without Vault, as here, the triggers send nothing and refuse nothing.
select is(
  pg_temp.try('alice', format('select public.send_message(%L, %L)',
    pg_temp.kept('alice-bob'), 'Toujours là')),
  'done',
  'writing works without the secrets of send-push'
);

select * from finish();

rollback;
