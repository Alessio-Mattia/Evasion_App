-- Revoking the QR code when it leaves the screen. A token stays valid for
-- 2 minutes: without this, someone could still scan the code after the user
-- closed the screen or switched to scanning, and the friendship would be
-- made without anyone seeing it.

-- Deletes the signed-in user's token that nobody has scanned yet: their QR
-- code stops working at once, and a scan of it fails like an expired one
-- (no_data_found). A scanned token is kept, so that the friendship it made
-- stays and the screen can still tell who scanned it. Calling it again, or
-- without a token, does nothing.
create function public.revoke_connection_token()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.connection_tokens
  where user_id = (select auth.uid())
    and used_at is null;
$$;

revoke all on function public.revoke_connection_token() from public, anon;
grant execute on function public.revoke_connection_token() to authenticated;
