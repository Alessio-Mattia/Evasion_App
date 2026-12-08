-- Push notifications, part A: the devices of each user, and which push
-- notifications they want. Sending comes next (send-push).
--
-- Rules (validated, provisional, mirrored in BusinessRules):
-- - a device is known by its FCM registration token; the app registers it
--   at each launch and when FCM renews it, and unregisters it before
--   signing out;
-- - one device belongs to one account: the same phone signed in to another
--   account moves to it;
-- - at most 10 devices per account, the least recently registered going
--   first (BusinessRules.pushDevicesMax);
-- - a device not registered for 60 days is forgotten
--   (BusinessRules.pushDeviceForgottenAfter);
-- - notification_prefs holds one switch per category (messages, matches,
--   events, groups); a missing one is on.

-- Tables ---------------------------------------------------------------------

create table public.push_tokens (
  token text primary key
    check (char_length(token) between 1 and 4096),
  user_id uuid not null references auth.users (id) on delete cascade,
  platform text not null check (platform in ('android', 'ios')),
  updated_at timestamptz not null default now()
);

create index push_tokens_user_id_idx on public.push_tokens (user_id);

-- Access ---------------------------------------------------------------------

alter table public.push_tokens enable row level security;

revoke all on public.push_tokens from anon, authenticated;

-- Written through the functions below, read by send-push only.
create policy "Push tokens are not accessible from the app"
  on public.push_tokens for all
  to anon, authenticated
  using (false)
  with check (false);

-- Notification preferences ---------------------------------------------------

-- Whether prefs is an object of the known categories, each true or false.
create function private.valid_notification_prefs(prefs jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select jsonb_typeof(prefs) = 'object'
    and not exists (
      select 1 from jsonb_each(prefs) as pref
      where pref.key not in ('messages', 'matches', 'events', 'groups')
        or jsonb_typeof(pref.value) <> 'boolean'
    );
$$;

alter table public.user_settings
  add constraint user_settings_notification_prefs_valid
    check (private.valid_notification_prefs(notification_prefs));

-- Whether user_id wants push notifications of category ('messages',
-- 'matches', 'events' or 'groups'): yes unless they turned it off.
create function private.wants_push(user_id uuid, category text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select (settings.notification_prefs ->> category)::boolean
      from public.user_settings as settings
      where settings.user_id = wants_push.user_id
    ),
    true
  );
$$;

revoke all on function private.wants_push(uuid, text) from public;

-- Functions ------------------------------------------------------------------

-- Registers the device token of the signed-in user on platform ('android'
-- or 'ios'): again at each launch, so that it is not forgotten. Taken from
-- another account signed in before on the same phone. Beyond 10 devices,
-- the least recently registered ones are forgotten.
--
-- Fails with check_violation for an empty or too long token, or an unknown
-- platform.
create function public.register_push_token(token text, platform text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
begin
  if me is null then
    raise exception 'not signed in' using errcode = 'insufficient_privilege';
  end if;

  insert into public.push_tokens as device (token, user_id, platform)
  values (token, me, platform)
  on conflict on constraint push_tokens_pkey do update
  set user_id = excluded.user_id,
    platform = excluded.platform,
    updated_at = now();

  -- BusinessRules.pushDevicesMax.
  delete from public.push_tokens as device
  where device.user_id = me
    and device.token not in (
      select kept.token from public.push_tokens as kept
      where kept.user_id = me
      order by kept.updated_at desc, kept.token
      limit 10
    );
end;
$$;

-- Unregisters token, a device of the signed-in user, before signing out:
-- it no longer receives their notifications. Does nothing for a token of
-- another account, or none.
create function public.unregister_push_token(token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_tokens as device
  where device.token = unregister_push_token.token
    and device.user_id = (select auth.uid());
$$;

revoke all on function public.register_push_token(text, text)
  from public, anon;
revoke all on function public.unregister_push_token(text) from public, anon;

grant execute on function public.register_push_token(text, text)
  to authenticated;
grant execute on function public.unregister_push_token(text)
  to authenticated;

-- Cleanup --------------------------------------------------------------------

-- Forgets the devices not registered for 60 days
-- (BusinessRules.pushDeviceForgottenAfter): uninstalled, or long unused.
create function private.purge_old_push_tokens()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_tokens
  where updated_at < now() - interval '60 days';
$$;

revoke all on function private.purge_old_push_tokens() from public;

select cron.schedule(
  'purge-old-push-tokens',
  '30 3 * * *',
  'select private.purge_old_push_tokens()'
);
