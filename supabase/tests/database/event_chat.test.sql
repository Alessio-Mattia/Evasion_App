begin;

create extension if not exists pgtap with schema extensions;

select plan(31);

-- Fixtures --------------------------------------------------------------------
-- Alice organizes a picnic, open, and a dinner on request. Bob blocked Eve.
-- Everything in a test happens at the same time: the times that matter are
-- moved back by hand.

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

-- The conversation of the event kept as key.
create function pg_temp.chat(key text)
returns uuid
language sql
as $$
  select id from public.conversations where group_id = pg_temp.kept(key);
$$;

-- person writes body in the chat of the event kept as key.
create function pg_temp.send(person text, key text, body text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.send_message(%L, %L)',
    pg_temp.chat(key), body));
$$;

-- The messages of the chat of the event kept as key that person reads, as
-- one line, the oldest first.
create function pg_temp.read(person text, key text)
returns text
language sql
as $$
  select coalesce(pg_temp.value_as(person, format(
    $q$select string_agg(body, ', ' order by created_at, body)
       from public.messages where conversation_id = %L$q$,
    pg_temp.chat(key))), 'nothing');
$$;

-- person joins the event kept as key.
create function pg_temp.join(person text, key text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.join_event(%L)',
    pg_temp.kept(key)));
$$;

-- Everything so far happened an hour ago: what was said, and who arrived.
create function pg_temp.an_hour_later()
returns void
language sql
as $$
  update public.messages set created_at = created_at - interval '1 hour';
  update public.conversation_members
  set joined_at = joined_at - interval '1 hour',
    last_read_at = last_read_at - interval '1 hour';
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave', 'eve']) as name;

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

insert into kept
select 'picnic', pg_temp.value_as('alice', $q$select public.create_event(
  'Pique-nique', null, 'food', 'open', null, 46.5191, 6.5668, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;
insert into kept
select 'dinner', pg_temp.value_as('alice', $q$select public.create_event(
  'Dîner', null, 'food', 'on_request', null, 46.5191, 6.5668, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;

-- The chat --------------------------------------------------------------------

select is(
  (select kind from public.conversations where id = pg_temp.chat('picnic')),
  'group',
  'an event gets its chat when created'
);
select is(
  pg_temp.value_as('alice', format(
    'select conversation_id from public.event_details(%L)',
    pg_temp.kept('picnic'))),
  pg_temp.chat('picnic')::text,
  'the organizer finds it with the event'
);
select is(pg_temp.send('alice', 'picnic', 'Bienvenue'), 'done',
  'the organizer writes in it');

select pg_temp.an_hour_later();
select pg_temp.join('bob', 'picnic');

select is(pg_temp.read('bob', 'picnic'), 'nothing',
  'a member does not read what was said before they arrived');
select is(pg_temp.send('bob', 'picnic', 'Salut'), 'done',
  'a member writes');
select is(pg_temp.read('alice', 'picnic'), 'Bienvenue, Salut',
  'and the others read it');

select is(
  pg_temp.value_as('carol', format(
    'select coalesce(conversation_id::text, %L) from public.event_details(%L)',
    'none', pg_temp.kept('picnic'))),
  'none',
  'someone outside the event does not get the chat'
);
select is(pg_temp.send('carol', 'picnic', 'Je peux venir ?'), 'error 42501',
  'nor writes in it');
select is(pg_temp.read('carol', 'picnic'), 'nothing',
  'nor reads it');

-- Requests ----------------------------------------------------------------------

select pg_temp.join('dave', 'dinner');

select is(pg_temp.send('dave', 'dinner', 'Bonjour'), 'error 42501',
  'a pending request does not write in the chat');

select pg_temp.try('alice', format('select public.accept_request(%L, %L)',
  pg_temp.kept('dinner'), pg_temp.user_id('dave')));

select is(pg_temp.send('dave', 'dinner', 'Merci !'), 'done',
  'once accepted, they do');

-- Blocks and suspensions ------------------------------------------------------------

select pg_temp.join('eve', 'picnic');
select pg_temp.send('eve', 'picnic', 'Coucou');

select is(pg_temp.read('bob', 'picnic'), 'Coucou, Salut',
  'inside the event, Bob reads Eve, whom he blocked');
select is(pg_temp.read('eve', 'picnic'), 'Coucou, Salut',
  'and Eve reads Bob');

-- Bob arrived 30 minutes ago and has read nothing since.
update public.conversation_members
set joined_at = now() - interval '30 minutes',
  last_read_at = now() - interval '30 minutes'
where user_id = pg_temp.user_id('bob')
  and conversation_id = pg_temp.chat('picnic');

select is(
  pg_temp.value_as('bob', $q$select row(kind, group_title,
      user_id is null and display_name is null, can_write, unread_count)::text
    from public.my_conversations()$q$),
  '(group,Pique-nique,t,t,1)',
  'the list shows the chat with the event title, unread: Eve''s message'
);

select private.suspend_user(pg_temp.user_id('eve'), interval '1 day',
  'Spam');

select is(pg_temp.read('bob', 'picnic'), 'Salut',
  'the messages of a suspended member are hidden');
select is(
  pg_temp.value_as('bob', $q$select unread_count
    from public.my_conversations()$q$),
  '0',
  'and no longer count as unread'
);

select private.lift_suspension(pg_temp.user_id('eve'));

select pg_temp.try('bob', format('select public.report_content(%L, %L, %L)',
  'message', (
    select id from public.messages
    where conversation_id = pg_temp.chat('picnic')
      and sender_id = pg_temp.user_id('eve')
    order by created_at desc limit 1
  ), 'spam'));
select is(
  pg_temp.value_as('bob', $q$select format('%s, %s unread',
      last_message_body, unread_count)
    from public.my_conversations()$q$),
  'Salut, 0 unread',
  'nor does a message the user reported, in the preview either'
);

-- Leaving -------------------------------------------------------------------------

select pg_temp.try('bob', format('select public.leave_event(%L)',
  pg_temp.kept('picnic')));

select is(pg_temp.read('bob', 'picnic'), 'nothing',
  'leaving the event leaves the chat and its history');
select is(pg_temp.send('bob', 'picnic', 'Encore là'), 'error 42501',
  'and its writing');
select is(
  pg_temp.value_as('bob', 'select count(*) from public.my_conversations()'),
  '0',
  'it is no longer in their list'
);

select pg_temp.an_hour_later();
select pg_temp.join('bob', 'picnic');

select is(pg_temp.read('bob', 'picnic'), 'nothing',
  'joining again starts the history over from the return');

select pg_temp.join('carol', 'picnic');
select pg_temp.try('alice', format('select public.remove_member(%L, %L)',
  pg_temp.kept('picnic'), pg_temp.user_id('carol')));

select is(pg_temp.send('carol', 'picnic', 'Pourquoi ?'), 'error 42501',
  'someone removed leaves the chat');

-- Handing over and the end ---------------------------------------------------------

select pg_temp.try('alice', format('select public.leave_event(%L)',
  pg_temp.kept('picnic')));

select is(pg_temp.send('alice', 'picnic', 'Au revoir'), 'error 42501',
  'the organizer who hands over leaves the chat');
select is(pg_temp.send('bob', 'picnic', 'Je prends le relais'), 'done',
  'the new organizer stays in it');
select is(
  pg_temp.value_as('eve', $q$select format('%s %s',
      last_message_sender_name, last_message_body)
    from public.my_conversations()$q$),
  'Bob Je prends le relais',
  'the list names who wrote the last message of an event'
);

insert into kept
select 'relay', id from public.messages where body = 'Je prends le relais';
select pg_temp.try('bob', format('select public.delete_message(%L)',
  pg_temp.kept('relay')));

select is(
  pg_temp.value_as('eve', $q$select format('%s %s',
      last_message_sender_name, coalesce(last_message_body, '(deleted)'))
    from public.my_conversations()$q$),
  'Bob (deleted)',
  'even once deleted'
);

-- The dinner ended yesterday.
update public.groups
set starts_at = now() - interval '1 day 2 hours',
  ends_at = now() - interval '1 day'
where id = pg_temp.kept('dinner');

select is(pg_temp.send('dave', 'dinner', 'Super soirée'), 'done',
  'members still write after the event ended');
select is(
  pg_temp.value_as('dave', $q$select group_title
    from public.my_conversations()$q$),
  'Dîner',
  'and still find the chat in their list'
);

insert into kept values ('dinner chat', pg_temp.chat('dinner'));
select pg_temp.try('alice', format('select public.cancel_event(%L)',
  pg_temp.kept('dinner')));

select is(
  (select count(*)::int from public.conversations
   where id = pg_temp.kept('dinner chat')),
  0,
  'the chat goes with its event'
);
select is(
  (select count(*)::int from public.messages
   where conversation_id = pg_temp.kept('dinner chat')),
  0,
  'and its messages too'
);

select throws_ok(
  $$insert into public.conversations (kind) values ('group')$$,
  '23514', null, 'a group conversation always belongs to an event'
);

select * from finish();

rollback;
