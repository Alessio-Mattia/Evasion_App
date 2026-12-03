-- Private groups of friends (G5): a chat of several people, not on the map.
--
-- Rules (validated, provisional, mirrored in BusinessRules):
-- - anyone creates a group, named with at most 60 characters, and is its
--   admin; at most 20 groups admin of at once;
-- - only the admin invites, and only their own friends; members need not be
--   friends with each other, and removing a friend does not remove them
--   from a group;
-- - an invitation is accepted or declined (a decline is not told); the
--   chat opens on accepting, from that moment;
-- - at most 50 members, admin and pending invitations included;
-- - the admin renames the group and removes members (told neutrally), or
--   cancels an invitation (not told); someone removed can be invited again;
-- - anyone leaves at any time; an admin who leaves, or deletes their
--   account, hands the group over to the member who arrived first, who is
--   told; alone, the group is deleted;
-- - as in events, blocks do not apply inside a group: whoever blocked
--   someone is told when that person arrives, and an invitation shows
--   whether someone the user blocked is a member. An invitation is never
--   refused because of a block: the admin would learn who blocked whom;
-- - a group has no end; its chat follows the rules of the event chat.
--
-- A private group is a row of groups of kind 'private', without the fields
-- of an event: it reuses the members, the roles, the chat and its
-- membership, and the hand-over. In a private group, a pending member is
-- an invited one. The functions of events refuse private groups.

-- The table --------------------------------------------------------------------

alter table public.groups
  alter column category drop not null,
  alter column exact_geog drop not null,
  alter column starts_at drop not null,
  alter column visible_until drop not null,
  add constraint groups_kind_fields check (
    (
      kind = 'event'
      and category is not null
      and exact_geog is not null
      and starts_at is not null
      and visible_until is not null
    )
    or (
      kind = 'private'
      and description is null
      and category is null
      and max_participants is null
      and exact_geog is null
      and starts_at is null
      and ends_at is null
      and visible_until is null
    )
  );

create index groups_private_organizer_idx on public.groups (organizer_id)
  where kind = 'private';

-- Notifications ------------------------------------------------------------------

alter table public.notifications
  drop constraint notifications_kind_check,
  add constraint notifications_kind_check
  check (kind in (
    'match', 'match_cancelled',
    -- To the organizer; other_user_id asked to join.
    'event_request',
    -- From the organizer (other_user_id) to a member or a requester.
    'event_accepted', 'event_changed', 'event_cancelled', 'event_removed',
    -- Without other_user_id: to a member, someone they blocked became a
    -- member too (who, they see in the member list); to the member who
    -- now organizes an event, its organizer having left.
    'event_blocked_member_joined', 'event_handed_over',
    -- From the admin of a private group (other_user_id): invited to it,
    -- removed from it.
    'group_invited', 'group_removed',
    -- Without other_user_id: as for events.
    'group_blocked_member_joined', 'group_handed_over'
  )),
  drop constraint notifications_event_title,
  add constraint notifications_event_title
  check (
    (kind like 'event\_%' or kind like 'group\_%')
    = (group_title is not null)
  ),
  drop constraint notifications_other_user,
  add constraint notifications_other_user
  check (
    (other_user_id is null)
    = (kind in ('event_blocked_member_joined', 'event_handed_over',
      'group_blocked_member_joined', 'group_handed_over'))
  );

-- As in add_event_participation, and a notification about a private group
-- stays without its person too: inside a group, blocks do not apply.
create or replace function public.my_notifications()
returns table (
  id uuid,
  kind text,
  user_id uuid,
  display_name text,
  avatar_path text,
  created_at timestamptz,
  read_at timestamptz,
  group_id uuid,
  group_title text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    notification.id,
    notification.kind,
    person.id,
    person.display_name,
    person.avatar_path,
    notification.created_at,
    notification.read_at,
    notification.group_id,
    notification.group_title
  from public.notifications as notification
  left join lateral public.get_public_profile(
    notification.other_user_id
  ) as person on true
  where notification.user_id = (select auth.uid())
    and (
      person.id is not null
      or notification.kind like 'event\_%'
      or notification.kind like 'group\_%'
    )
  order by notification.created_at desc
  limit 100;
$$;

-- As in add_event_participation, told as about a group in a private group.
create or replace function private.notify_blockers_of_newcomer(
  event public.groups,
  newcomer uuid,
  actor uuid
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications (user_id, kind, group_id, group_title)
  select member.user_id,
    case when event.kind = 'private' then 'group_blocked_member_joined'
      else 'event_blocked_member_joined' end,
    event.id, event.title
  from public.group_members as member
  join public.blocks as block
    on block.blocker_id = member.user_id and block.blocked_id = newcomer
  where member.group_id = event.id
    and member.status = 'accepted'
    and member.user_id not in (newcomer, actor);
$$;

-- Handing over -------------------------------------------------------------------

-- As in add_event_participation, for private groups too: their admin is
-- handed over the same way; alone, the group is deleted without telling the
-- people still invited (their invitation goes with it).
create or replace function private.hand_over_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups;
  next_organizer uuid;
begin
  select * into event from public.groups as existing
  where existing.id = event_id for update;
  if event.id is null then
    return;
  end if;

  select member.user_id into next_organizer
  from public.group_members as member
  where member.group_id = event_id
    and member.user_id <> event.organizer_id
    and member.status = 'accepted'
  order by member.joined_at, member.user_id
  limit 1;

  if next_organizer is null then
    if event.kind = 'event' then
      perform private.notify_event_members(event, 'event_cancelled', true);
    end if;
    delete from public.groups as gone where gone.id = event_id;
    return;
  end if;

  delete from public.group_members as member
  where member.group_id = event_id and member.user_id = event.organizer_id;
  update public.group_members as member
  set role = 'organizer'
  where member.group_id = event_id and member.user_id = next_organizer;
  update public.groups as changed
  set organizer_id = next_organizer
  where changed.id = event_id;
  insert into public.notifications (user_id, kind, group_id, group_title)
  values (next_organizer,
    case when event.kind = 'private' then 'group_handed_over'
      else 'event_handed_over' end,
    event_id, event.title);
end;
$$;

-- Events only ----------------------------------------------------------------------
-- join_event, update_event and the organizer's decisions (my_event) already
-- refuse a private group: it has no visible_until. These three did not
-- look at it.

-- As in add_event_participation, for events only.
create or replace function public.leave_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
begin
  if not exists (
    select 1 from public.groups as event
    where event.id = event_id and event.kind = 'event'
  ) then
    return;
  end if;

  if exists (
    select 1 from public.groups as event
    where event.id = event_id and event.organizer_id = me
  ) then
    perform private.hand_over_event(event_id);
    return;
  end if;

  delete from public.group_members as member
  where member.group_id = event_id and member.user_id = me;
end;
$$;

-- As in add_event_participation, for events only.
create or replace function public.cancel_event(event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  event public.groups;
begin
  select * into event from public.groups as existing
  where existing.id = event_id
    and existing.kind = 'event'
    and existing.organizer_id = (select auth.uid())
  for update;
  if event.id is null then
    raise exception 'no such event of the user'
      using errcode = 'no_data_found';
  end if;

  perform private.notify_event_members(event, 'event_cancelled', true);
  delete from public.groups as gone where gone.id = event_id;
end;
$$;

-- As in moderation_follow_ups, for events only.
create or replace function public.event_members(event_id uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_path text,
  role public.group_role,
  status public.group_member_status,
  joined_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select member.user_id, profile.display_name, profile.avatar_path,
    member.role, member.status, member.joined_at
  from public.group_members as member
  join public.profiles as profile on profile.id = member.user_id
  join public.groups as event
    on event.id = member.group_id and event.kind = 'event'
  join public.group_members as mine
    on mine.group_id = member.group_id
    and mine.user_id = (select auth.uid())
    and mine.status = 'accepted'
  where member.group_id = event_members.event_id
    and profile.is_complete
    and not private.is_suspended(member.user_id)
    and (member.status = 'accepted' or mine.role = 'organizer')
  order by member.role = 'organizer' desc, member.status, member.joined_at;
$$;

-- Creating and inviting -------------------------------------------------------------

-- Invites friend_ids, the signed-in user's friends, to target, a private
-- group the user is the admin of: each is told. The user, people already
-- in the group or invited, and repeated ids are left out.
--
-- Fails with insufficient_privilege when someone is not a friend of the
-- user, and program_limit_exceeded beyond 50 members, invitations
-- included (BusinessRules.privateGroupMembersMax).
create function private.invite_friends(target public.groups, friend_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  invited uuid[];
begin
  select coalesce(array_agg(distinct friend), '{}') into invited
  from unnest(coalesce(friend_ids, '{}')) as friend
  where friend is not null
    and friend <> me
    and not exists (
      select 1 from public.group_members as member
      where member.group_id = target.id and member.user_id = friend
    );

  if exists (
    select 1 from unnest(invited) as friend
    where not private.are_friends(me, friend)
  ) then
    raise exception 'only friends can be invited'
      using errcode = 'insufficient_privilege';
  end if;

  if (
    select count(*) from public.group_members as member
    where member.group_id = target.id
  ) + cardinality(invited) > 50 then
    raise exception 'a group has at most 50 members'
      using errcode = 'program_limit_exceeded';
  end if;

  insert into public.group_members (group_id, user_id, status)
  select target.id, friend, 'pending' from unnest(invited) as friend;

  insert into public.notifications (user_id, kind, other_user_id, group_id,
    group_title)
  select friend, 'group_invited', me, target.id, target.title
  from unnest(invited) as friend;
end;
$$;

revoke all on function private.invite_friends(public.groups, uuid[])
  from public;

-- The private group group_id the signed-in user is the admin of, locked;
-- fails with no_data_found otherwise.
create function private.my_group(group_id uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  target public.groups;
begin
  select * into target from public.groups as existing
  where existing.id = group_id
    and existing.kind = 'private'
    and existing.organizer_id = (select auth.uid())
  for update;
  if target.id is null then
    raise exception 'no such group of the user'
      using errcode = 'no_data_found';
  end if;
  return target;
end;
$$;

revoke all on function private.my_group(uuid) from public;

-- title once trimmed, or check_violation when empty or longer than 60
-- characters (BusinessRules.groupTitleMaxLength).
create function private.checked_group_title(title text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  kept text := private.trim_text(title);
begin
  if kept is null or kept = '' or char_length(kept) > 60 then
    raise exception 'a group title has from 1 to 60 characters'
      using errcode = 'check_violation';
  end if;
  return kept;
end;
$$;

revoke all on function private.checked_group_title(text) from public;

-- Creates a private group named title, with the signed-in user as its
-- admin, invites friend_ids (possibly none) and returns its id.
--
-- Fails with:
-- - insufficient_privilege for an incomplete profile, or when someone
--   invited is not a friend;
-- - check_violation for an empty title or one too long;
-- - program_limit_exceeded when the user is already the admin of 20
--   groups (BusinessRules.privateGroupsMax), or beyond 50 members.
create function public.create_private_group(
  title text,
  friend_ids uuid[] default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  kept_title text := private.checked_group_title(title);
  created public.groups;
begin
  if not exists (
    select 1 from public.profiles where id = me and is_complete
  ) then
    raise exception 'the profile must be complete to create a group'
      using errcode = 'insufficient_privilege';
  end if;

  -- Serializes the creations of the user, for the count below.
  perform pg_advisory_xact_lock(hashtext('private_groups:' || me::text));
  if (
    select count(*) from public.groups as existing
    where existing.kind = 'private' and existing.organizer_id = me
  ) >= 20 then
    raise exception 'too many groups'
      using errcode = 'program_limit_exceeded';
  end if;

  insert into public.groups (kind, organizer_id, title)
  values ('private', me, kept_title)
  returning * into created;

  insert into public.group_members (group_id, user_id, role)
  values (created.id, me, 'organizer');

  perform private.invite_friends(created, friend_ids);
  return created.id;
end;
$$;

-- Invites friend_ids to the user's group group_id. Fails with
-- no_data_found when the user is not its admin, and like
-- create_private_group otherwise.
create function public.invite_to_group(group_id uuid, friend_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
begin
  perform private.invite_friends(private.my_group(group_id), friend_ids);
end;
$$;

-- Accepts the invitation to group_id, or declines it (the admin is not
-- told, and can invite again). Accepted, the user enters its chat from now
-- on, and the members who blocked them are told. Fails with no_data_found
-- without such an invitation, and insufficient_privilege when accepting
-- with an incomplete profile.
create function public.respond_to_invitation(group_id uuid, accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  target public.groups;
begin
  select * into target from public.groups as existing
  where existing.id = group_id
    and existing.kind = 'private'
    and exists (
      select 1 from public.group_members as member
      where member.group_id = existing.id
        and member.user_id = me
        and member.status = 'pending'
    )
  for update;
  if target.id is null then
    raise exception 'no such invitation'
      using errcode = 'no_data_found';
  end if;

  if not accept then
    delete from public.group_members as member
    where member.group_id = group_id and member.user_id = me;
    return;
  end if;

  if not exists (
    select 1 from public.profiles where id = me and is_complete
  ) then
    raise exception 'the profile must be complete to join'
      using errcode = 'insufficient_privilege';
  end if;

  -- The arrival counts from now, for the history of the chat.
  update public.group_members as member
  set status = 'accepted', joined_at = now()
  where member.group_id = group_id and member.user_id = me;

  perform private.notify_blockers_of_newcomer(target, me, me);
end;
$$;

-- The admin's decisions --------------------------------------------------------------

-- Renames the user's group group_id. Fails with no_data_found when the user
-- is not its admin, and check_violation for an empty title or one too long.
create function public.rename_group(group_id uuid, title text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  kept_title text := private.checked_group_title(title);
begin
  perform private.my_group(group_id);
  update public.groups as changed
  set title = kept_title
  where changed.id = group_id;
end;
$$;

-- Removes the member user_id from the user's group group_id, who is told
-- neutrally, or cancels their invitation, which is not told. They can be
-- invited again. Fails with no_data_found without such a member or group.
create function public.remove_group_member(group_id uuid, user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  target public.groups := private.my_group(group_id);
  removed_status public.group_member_status;
begin
  delete from public.group_members as member
  where member.group_id = group_id
    and member.user_id = user_id
    and member.user_id <> target.organizer_id
  returning member.status into removed_status;
  if removed_status is null then
    raise exception 'no such member'
      using errcode = 'no_data_found';
  end if;

  if removed_status = 'accepted' then
    insert into public.notifications (user_id, kind, other_user_id,
      group_id, group_title)
    values (user_id, 'group_removed', target.organizer_id, group_id,
      target.title);
  end if;
end;
$$;

-- Leaves the private group group_id, or declines its invitation. The admin
-- hands it over to the member who arrived first; alone, it is deleted.
-- Leaving a group the user is not in does nothing.
create function public.leave_group(group_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
begin
  if exists (
    select 1 from public.groups as target
    where target.id = group_id
      and target.kind = 'private'
      and target.organizer_id = me
  ) then
    perform private.hand_over_event(group_id);
    return;
  end if;

  delete from public.group_members as member
  using public.groups as target
  where member.group_id = group_id
    and member.user_id = me
    and target.id = member.group_id
    and target.kind = 'private';
end;
$$;

-- Reading ----------------------------------------------------------------------------

-- The private groups of the signed-in user, and their invitations: the
-- invitations first, then the latest arrivals. has_blocked_member says
-- whether someone the user blocked is a member (never whether someone
-- blocked the user), to warn before accepting. conversation_id is set for
-- the members only.
create function public.my_groups()
returns table (
  id uuid,
  title text,
  admin_id uuid,
  admin_name text,
  admin_avatar_path text,
  member_count integer,
  my_role public.group_role,
  my_status public.group_member_status,
  -- When the user was invited, or arrived.
  since timestamptz,
  has_blocked_member boolean,
  conversation_id uuid
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    target.id,
    target.title,
    target.organizer_id,
    admin.display_name,
    admin.avatar_path,
    private.event_participants(target.id),
    mine.role,
    mine.status,
    mine.joined_at,
    exists (
      select 1
      from public.group_members as member
      join public.blocks as block
        on block.blocked_id = member.user_id
        and block.blocker_id = (select auth.uid())
      where member.group_id = target.id and member.status = 'accepted'
    ),
    case when mine.status = 'accepted' then conversation.id end
  from public.group_members as mine
  join public.groups as target
    on target.id = mine.group_id and target.kind = 'private'
  join public.profiles as admin on admin.id = target.organizer_id
  left join public.conversations as conversation
    on conversation.group_id = target.id
  where mine.user_id = (select auth.uid())
  order by mine.status = 'pending' desc, mine.joined_at desc;
$$;

-- The members of the private group group_id, for its members only: the
-- admin first, then by arrival. The admin also sees the invitations.
-- Blocks do not apply here; suspended members are hidden.
create function public.group_members(group_id uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_path text,
  role public.group_role,
  status public.group_member_status,
  joined_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select member.user_id, profile.display_name, profile.avatar_path,
    member.role, member.status, member.joined_at
  from public.group_members as member
  join public.profiles as profile on profile.id = member.user_id
  join public.groups as target
    on target.id = member.group_id and target.kind = 'private'
  join public.group_members as mine
    on mine.group_id = member.group_id
    and mine.user_id = (select auth.uid())
    and mine.status = 'accepted'
  where member.group_id = group_members.group_id
    and profile.is_complete
    and not private.is_suspended(member.user_id)
    and (member.status = 'accepted' or mine.role = 'organizer')
  order by member.role = 'organizer' desc, member.status, member.joined_at;
$$;

-- As in create_event_chat, with group_kind ('event' or 'private') as a last
-- column, null for a private conversation.
drop function public.my_conversations();

create function public.my_conversations()
returns table (
  conversation_id uuid,
  user_id uuid,
  display_name text,
  avatar_path text,
  can_write boolean,
  last_message_body text,
  last_message_is_mine boolean,
  last_message_at timestamptz,
  unread_count integer,
  kind text,
  group_id uuid,
  group_title text,
  group_kind text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    conversation.id,
    person.id,
    person.display_name,
    person.avatar_path,
    conversation.kind = 'group'
      or private.are_friends(conversation.user_a, conversation.user_b),
    last_message.body,
    last_message.sender_id = (select auth.uid()),
    coalesce(
      last_message.created_at,
      case when conversation.kind = 'group' then member.joined_at
        else conversation.created_at end
    ),
    (
      select count(*)::integer
      from public.messages as unread
      where unread.conversation_id = conversation.id
        and unread.sender_id <> (select auth.uid())
        and unread.deleted_at is null
        and unread.created_at > member.last_read_at
        and private.can_read_message(unread.conversation_id,
          unread.sender_id, unread.created_at)
    ),
    conversation.kind,
    conversation.group_id,
    target.title,
    target.kind::text
  from public.conversation_members as member
  join public.conversations as conversation
    on conversation.id = member.conversation_id
  left join public.groups as target on target.id = conversation.group_id
  left join lateral public.get_public_profile(
    case
      when conversation.kind <> 'private' then null
      when conversation.user_a = (select auth.uid()) then conversation.user_b
      else conversation.user_a
    end
  ) as person on true
  left join lateral (
    select message.body, message.sender_id, message.created_at
    from public.messages as message
    where message.conversation_id = conversation.id
      and private.can_read_message(message.conversation_id,
        message.sender_id, message.created_at)
    order by message.created_at desc
    limit 1
  ) as last_message on true
  where member.user_id = (select auth.uid())
    and (conversation.kind = 'group' or person.id is not null)
  order by 8 desc;
$$;

-- Access to the functions ------------------------------------------------------------

revoke all on function public.create_private_group(text, uuid[])
  from public, anon;
revoke all on function public.invite_to_group(uuid, uuid[]) from public, anon;
revoke all on function public.respond_to_invitation(uuid, boolean)
  from public, anon;
revoke all on function public.rename_group(uuid, text) from public, anon;
revoke all on function public.remove_group_member(uuid, uuid)
  from public, anon;
revoke all on function public.leave_group(uuid) from public, anon;
revoke all on function public.my_groups() from public, anon;
revoke all on function public.group_members(uuid) from public, anon;
revoke all on function public.my_conversations() from public, anon;

grant execute on function public.create_private_group(text, uuid[])
  to authenticated;
grant execute on function public.invite_to_group(uuid, uuid[])
  to authenticated;
grant execute on function public.respond_to_invitation(uuid, boolean)
  to authenticated;
grant execute on function public.rename_group(uuid, text) to authenticated;
grant execute on function public.remove_group_member(uuid, uuid)
  to authenticated;
grant execute on function public.leave_group(uuid) to authenticated;
grant execute on function public.my_groups() to authenticated;
grant execute on function public.group_members(uuid) to authenticated;
grant execute on function public.my_conversations() to authenticated;
