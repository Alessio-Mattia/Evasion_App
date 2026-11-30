-- Suspending an account, after a review of reports: for a while or for good.
-- A suspended user cannot sign in, their open sessions are closed, and their
-- profile disappears everywhere (profile, posts, map, crossings, friends,
-- conversations), as for a block.
--
-- Done by the two of us from the SQL editor of Supabase Studio, never from
-- the app:
--   select private.suspend_user('<user id>', interval '7 days', 'reason');
--   select private.suspend_user('<user id>', null, 'reason');  -- for good
--   select private.lift_suspension('<user id>');
--
-- Limit: the access token already given stays valid until it expires (an
-- hour at most). Meanwhile the user could still write, but nobody sees them.

create table private.suspensions (
  user_id uuid primary key references auth.users (id) on delete cascade,
  -- Null: for good.
  suspended_until timestamptz,
  reason text not null check (btrim(reason) <> ''),
  created_at timestamptz not null default now()
);

alter table private.suspensions enable row level security;
revoke all on private.suspensions from public, anon, authenticated;

-- Written and read in Studio only.
create policy "Suspensions are not accessible from the app"
  on private.suspensions for all to anon, authenticated
  using (false) with check (false);

-- Whether user_id is suspended now. A suspension for a while ends by itself.
create function private.is_suspended(user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.suspensions as suspension
    where suspension.user_id = is_suspended.user_id
      and (
        suspension.suspended_until is null
        or suspension.suspended_until > now()
      )
  );
$$;

revoke all on function private.is_suspended(uuid) from public;

-- As in create_blocks_and_public_profiles, and nobody sees a suspended user,
-- nor does a suspended user see anyone. Every profile, its pages and photos,
-- the posts (through can_view_post), the crossings, the friends and the
-- conversations (through get_public_profile) go through it.
create or replace function private.can_view_profile(target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
    and exists (
      select 1 from public.profiles
      where id = (select auth.uid()) and is_complete
    )
    and exists (
      select 1 from public.profiles
      where id = target and is_complete
    )
    and not private.is_blocked((select auth.uid()), target)
    and not private.is_suspended(target)
    and not private.is_suspended((select auth.uid()));
$$;

-- Suspends target for duration, or for good when it is null, for reason:
-- Supabase Auth refuses their sign-in (banned_until) and their open
-- sessions are closed. Suspending again replaces the previous suspension.
create function private.suspend_user(
  target uuid,
  duration interval,
  reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
begin
  if duration is not null and duration <= interval '0' then
    raise exception 'a suspension lasts a positive time, or null for good'
      using errcode = 'check_violation';
  end if;

  insert into private.suspensions as suspension (user_id, suspended_until,
    reason)
  values (target, now() + duration, reason)
  on conflict (user_id) do update
  set suspended_until = excluded.suspended_until,
    reason = excluded.reason,
    created_at = now();

  -- For good: far away, which Supabase Auth reads as a date ('infinity'
  -- is not one for it).
  update auth.users
  set banned_until = coalesce(now() + duration, now() + interval '100 years')
  where id = target;

  -- Their refresh tokens go with the sessions.
  delete from auth.sessions where user_id = target;
end;
$$;

-- Lifts the suspension of target: they can sign in again, and are seen
-- again.
create function private.lift_suspension(target uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.suspensions where user_id = target;
  update auth.users set banned_until = null where id = target;
end;
$$;

-- From Studio only: nobody can call them from the app.
revoke all on function private.suspend_user(uuid, interval, text) from public;
revoke all on function private.lift_suspension(uuid) from public;
