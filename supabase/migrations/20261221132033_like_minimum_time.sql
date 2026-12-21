-- A like now stays at least 7 days before it can be removed. Until now,
-- liking then removing at once told whether the friend had liked the user
-- (a match, or none) without the friend ever knowing. The like now has to
-- stand, and the friend can like back in the meantime.
--
-- The 7 days run from the first like: changing the message does not start
-- them again. Cancelling a match (the other is told), removing a friend and
-- blocking someone stay possible at any time.

create or replace function public.remove_like(friend_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  liker uuid := (select auth.uid());
  removed integer;
begin
  perform pg_advisory_xact_lock(
    hashtextextended(
      least(liker, friend_id)::text || greatest(liker, friend_id)::text, 0
    )
  );

  if exists (
    select 1 from public.matches as match
    where match.user_a = least(liker, friend_id)
      and match.user_b = greatest(liker, friend_id)
  ) then
    raise exception 'a like cannot be removed after a match: cancel it'
      using errcode = 'check_violation';
  end if;

  -- BusinessRules.likeMinimumTime.
  if exists (
    select 1 from public.likes as recent
    where recent.liker = liker
      and recent.liked = friend_id
      and recent.created_at > now() - interval '7 days'
  ) then
    raise exception 'a like cannot be removed in its first 7 days'
      using errcode = 'program_limit_exceeded';
  end if;

  delete from public.likes as like_row
  where like_row.liker = liker and like_row.liked = friend_id;
  get diagnostics removed = row_count;

  if removed > 0 then
    insert into public.like_cooldowns (liker, liked)
    values (liker, friend_id)
    on conflict on constraint like_cooldowns_pkey
    do update set removed_at = now();
  end if;
end;
$$;
