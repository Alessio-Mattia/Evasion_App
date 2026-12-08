-- Blocking through functions only, and the list of the people one blocked.
--
-- Writing to blocks directly told whether an id belongs to an account: a
-- foreign key error for an unknown one. block_user answers the same either
-- way, so nobody can probe ids; the table is now only read and written
-- through these functions.

-- Access ---------------------------------------------------------------------

revoke insert, delete on public.blocks from authenticated;

drop policy "Users can block someone" on public.blocks;
drop policy "Users can unblock someone" on public.blocks;

-- Functions ------------------------------------------------------------------

-- Blocks user_id for the signed-in user: the friendship ends at once (see
-- end_friendship_on_block), and each disappears for the other. Blocking
-- again, or an id that belongs to nobody, does nothing and says nothing.
-- Fails with check_violation for the user themselves.
create function public.block_user(user_id uuid)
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
  if user_id = me then
    raise exception 'a user cannot block themselves'
      using errcode = 'check_violation';
  end if;

  insert into public.blocks (blocker_id, blocked_id)
  select me, account.id
  from auth.users as account
  where account.id = user_id
  on conflict do nothing;
end;
$$;

-- Unblocks user_id for the signed-in user, if they blocked them. The
-- friendship does not come back: meeting again and scanning a QR code does.
create function public.unblock_user(user_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.blocks as block
  where block.blocker_id = (select auth.uid())
    and block.blocked_id = unblock_user.user_id;
$$;

-- The people the signed-in user blocked, the latest first, to unblock them.
-- Never those who blocked the user. Only a name: their photo stays hidden
-- (see can_view_avatar); null for a profile never completed.
create function public.my_blocked_people()
returns table (
  user_id uuid,
  display_name text,
  blocked_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select block.blocked_id, profile.display_name, block.created_at
  from public.blocks as block
  left join public.profiles as profile on profile.id = block.blocked_id
  where block.blocker_id = (select auth.uid())
  order by block.created_at desc, block.blocked_id;
$$;

revoke all on function public.block_user(uuid) from public, anon;
revoke all on function public.unblock_user(uuid) from public, anon;
revoke all on function public.my_blocked_people() from public, anon;

grant execute on function public.block_user(uuid) to authenticated;
grant execute on function public.unblock_user(uuid) to authenticated;
grant execute on function public.my_blocked_people() to authenticated;
