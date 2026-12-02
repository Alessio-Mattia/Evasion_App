begin;

create extension if not exists pgtap with schema extensions;

select plan(24);

-- Fixtures --------------------------------------------------------------------
-- Alice and Bob are friends, with a private conversation. Carol and Dave
-- are someone else. Alice organizes a picnic.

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

-- person sends body in the conversation of Alice and Bob: 'done', or the
-- error code.
create function pg_temp.send(person text, body text)
returns text
language sql
as $$
  select pg_temp.try(person, format('select public.send_message(%L, %L)',
    pg_temp.kept('chat'), body));
$$;

-- How many messages of the conversation of Alice and Bob person reads.
create function pg_temp.messages_read(person text)
returns integer
language sql
as $$
  select pg_temp.value_as(person, format(
    'select count(*) from public.messages where conversation_id = %L',
    pg_temp.kept('chat')))::integer;
$$;

insert into people (name, id)
select name, gen_random_uuid()
from unnest(array['alice', 'bob', 'carol', 'dave']) as name;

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

insert into kept
select 'chat', pg_temp.value_as('alice', format(
  'select public.open_private_conversation(%L)', pg_temp.user_id('bob')))::uuid;

-- Blanks ----------------------------------------------------------------------

select is(
  private.trim_text(E'\n\t   Salut ! 　\r\n'),
  'Salut !',
  'trim_text removes the blanks Dart removes, not only spaces'
);

select is(pg_temp.send('alice', E'\n\n\t'), 'error 23514',
  'a message of line breaks only is refused');
select is(pg_temp.send('alice', E'  Salut\n'), 'done',
  'a message with text is sent');
select is(
  (select body from public.messages
   where conversation_id = pg_temp.kept('chat')),
  'Salut',
  'without its blanks at both ends'
);
select throws_ok(
  format($$insert into public.messages (conversation_id, sender_id, body)
    values (%L, %L, E'\r\n')$$, pg_temp.kept('chat'),
    pg_temp.user_id('alice')),
  '23514', null, 'the table refuses it too'
);

select is(
  pg_temp.try('alice', format(
    'select public.like_friend(%L, %L)', pg_temp.user_id('bob'), E'\n \n')),
  'done',
  'a like with a message of line breaks only is sent'
);
select is(
  (select message from public.likes
   where liker = pg_temp.user_id('alice')),
  null,
  'without a message'
);

select is(
  pg_temp.try('carol', format(
    'select public.report_content(%L, %L, %L, %L)', 'profile',
    pg_temp.user_id('dave'), 'spam', E'\n\n')),
  'done',
  'a report with details of line breaks only is sent'
);
select is(
  (select details from public.reports
   where reporter_id = pg_temp.user_id('carol')),
  null,
  'without details'
);

select is(
  pg_temp.try('alice', format(
    $q$select public.create_event(%L, null, 'food', 'open', null, 46.5191,
      6.5668, 46.5191, 6.5668, now() + interval '2 days')$q$, E'\n\t')),
  'error 23514',
  'an event titled with blanks only is refused'
);

select is(
  pg_temp.try('alice', format(
    'update public.profiles set display_name = %L where id = %L', E'\n',
    pg_temp.user_id('alice'))),
  'error 23514',
  'a name of line breaks only is refused'
);
select is(
  pg_temp.try('alice', format(
    $q$insert into public.profile_pages (position, type, content)
      values (0, 'text', %L)$q$, jsonb_build_object('text', E'\n\n'))),
  'error 23514',
  'a profile page of line breaks only is refused'
);
select throws_ok(
  format($$insert into public.posts (author_id, image_path, exact_geog,
      expires_at, caption)
    values (%L, %L, 'POINT(6.5668 46.5191)', now() + interval '1 day',
      E'\n')$$,
    pg_temp.user_id('alice'), pg_temp.user_id('alice')::text || '/p.jpg'),
  '23514', null, 'a post caption of line breaks only is refused'
);

-- Suspended accounts and messages ---------------------------------------------

select private.suspend_user(pg_temp.user_id('bob'), interval '7 days',
  'Harcèlement');

select is(pg_temp.send('bob', 'Encore moi'), 'error 42501',
  'a suspended account cannot write, while their token stays valid');
select is(pg_temp.messages_read('bob'), 0,
  'nor read their conversations');
select is(pg_temp.send('alice', 'Tu es là ?'), 'error 42501',
  'nobody writes to a suspended friend');
select is(pg_temp.messages_read('alice'), 0,
  'and the conversation, even already open, shows nothing more');

select private.lift_suspension(pg_temp.user_id('bob'));

select is(pg_temp.send('bob', 'Désolé'), 'done',
  'once the suspension is lifted, they write again');
select is(pg_temp.messages_read('alice'), 2,
  'and the conversation is back for both');

-- Events ----------------------------------------------------------------------

insert into kept
select 'picnic', pg_temp.value_as('alice', $q$select public.create_event(
  'Pique-nique', null, 'food', 'open', null, 46.5191, 6.5668, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;
insert into kept
select 'dinner', pg_temp.value_as('alice', $q$select public.create_event(
  'Dîner', null, 'food', 'on_request', null, 46.5191, 6.5668, 46.5191,
  6.5668, now() + interval '2 days')$q$)::uuid;

select pg_temp.try('bob', format('select public.join_event(%L)',
  pg_temp.kept('picnic')));
select pg_temp.try('carol', format('select public.join_event(%L)',
  pg_temp.kept('picnic')));
select pg_temp.try('dave', format('select public.join_event(%L)',
  pg_temp.kept('dinner')));

select private.suspend_user(pg_temp.user_id('carol'), null, 'Spam');

select is(
  pg_temp.value_as('alice', format(
    $q$select string_agg(display_name, ', ' order by display_name)
      from public.event_members(%L)$q$, pg_temp.kept('picnic'))),
  'Alice, Bob',
  'a suspended member no longer shows in the member list'
);
select is(
  pg_temp.value_as('alice', format(
    'select participant_count from public.event_details(%L)',
    pg_temp.kept('picnic'))),
  '3',
  'but still counts as a participant, until they leave'
);

select pg_temp.try('alice', format('select public.remove_member(%L, %L)',
  pg_temp.kept('picnic'), pg_temp.user_id('bob')));
select pg_temp.try('alice', format('select public.refuse_request(%L, %L)',
  pg_temp.kept('dinner'), pg_temp.user_id('dave')));

select is(
  pg_temp.value_as('bob', format(
    'select count(*) from public.event_details(%L)', pg_temp.kept('picnic'))),
  '0',
  'someone removed no longer sees the event'
);
select is(
  pg_temp.value_as('bob', $q$select count(*) from public.events_in_area(
    46.50, 6.55, 46.53, 6.58)$q$),
  '1',
  'nor on the map, where other events still show'
);
select is(
  pg_temp.value_as('dave', format(
    'select count(*) from public.event_details(%L)', pg_temp.kept('dinner'))),
  '0',
  'someone refused no longer sees it either'
);

select * from finish();

rollback;
