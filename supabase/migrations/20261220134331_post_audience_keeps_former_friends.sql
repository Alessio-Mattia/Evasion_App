-- A post for a list of friends no longer fails when the list names someone
-- who is not, or no longer, a friend of the author: the failure told the
-- author they had been unfriended or blocked. The list is saved as the
-- author chose it, and only the author reads it back, so it reveals nothing
-- either. Who sees the post does not change: can_view_post checks the
-- friendship at each read, so someone listed who is no longer a friend does
-- not see the post, and sees it again if they become friends again. When no
-- one listed is still a friend, the post is published and only its author
-- sees it.
--
-- An id with no account (a friend who deleted theirs) is left out of the
-- list without an error, for the same reason. A list that is empty, holds a
-- null, or comes with another audience still fails with check_violation, as
-- a malformed request.

create or replace function private.check_post_audience(author uuid,
  audience public.post_audience, audience_ids uuid[])
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if audience = 'selected' then
    if coalesce(cardinality(audience_ids), 0) = 0
      or exists (
        select 1 from unnest(audience_ids) as member(id)
        where member.id is null
      )
    then
      raise exception 'a selected audience needs a list of friends'
        using errcode = 'check_violation';
    end if;
  elsif coalesce(cardinality(audience_ids), 0) > 0 then
    raise exception 'audience_ids is only for a selected audience'
      using errcode = 'check_violation';
  end if;
end;
$$;

-- Unchanged but for the list, which leaves out the ids with no account.
create or replace function public.create_post(
  image_path text,
  device_latitude double precision,
  device_longitude double precision,
  place_latitude double precision default null,
  place_longitude double precision default null,
  location_precision public.post_precision default 'fuzzy',
  lifetime_minutes integer default 1440,
  audience public.post_audience default 'everyone',
  audience_ids uuid[] default null,
  caption text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  author uuid := (select auth.uid());
  device extensions.geography;
  place extensions.geography;
  new_post_id uuid;
begin
  -- Locks the author's profile: two posts created at the same time cannot
  -- both pass the quota check.
  perform 1 from public.profiles as profile
  where profile.id = author and profile.is_complete
  for update;
  if not found then
    raise exception 'the profile must be complete to post'
      using errcode = 'insufficient_privilege';
  end if;

  -- At most 5 active posts (BusinessRules.activePostsMax).
  if (
    select count(*) from public.posts as post
    where post.author_id = author and post.expires_at > now()
  ) >= 5 then
    raise exception 'too many active posts'
      using errcode = 'program_limit_exceeded';
  end if;

  device := private.point_from(device_latitude, device_longitude);
  if device is null then
    raise exception 'the device position is required'
      using errcode = 'check_violation';
  end if;
  if (place_latitude is null) <> (place_longitude is null) then
    raise exception 'a place needs both a latitude and a longitude'
      using errcode = 'check_violation';
  end if;
  place := coalesce(private.point_from(place_latitude, place_longitude), device);
  if not extensions.st_dwithin(place, device, 5000) then
    raise exception 'the place is too far from the device position'
      using errcode = 'check_violation';
  end if;

  perform private.check_post_lifetime(lifetime_minutes);
  perform private.check_post_audience(author, audience, audience_ids);

  if not exists (
    select 1 from storage.objects as object
    where object.bucket_id = 'post-photos' and object.name = image_path
  ) then
    raise exception 'image_path must point to an uploaded photo'
      using errcode = 'check_violation';
  end if;

  insert into public.posts (
    author_id, image_path, caption, exact_geog, location_precision, audience,
    expires_at
  )
  values (
    author, image_path, caption, place, location_precision, audience,
    now() + make_interval(mins => lifetime_minutes)
  )
  returning id into new_post_id;

  if audience = 'selected' then
    insert into public.post_audience_members (post_id, user_id)
    select distinct new_post_id, member.id
    from unnest(audience_ids) as member(id)
    where exists (
      select 1 from auth.users as account where account.id = member.id
    );
  end if;

  return new_post_id;
end;
$$;

create or replace function public.update_post(
  post_id uuid,
  audience public.post_audience default null,
  audience_ids uuid[] default null,
  lifetime_minutes integer default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  author uuid := (select auth.uid());
  post public.posts;
  new_audience public.post_audience;
begin
  select * into post
  from public.posts as existing
  where existing.id = post_id
    and existing.author_id = author
    and existing.expires_at > now()
  for update;
  if not found then
    raise exception 'post not found' using errcode = 'no_data_found';
  end if;

  if audience is not null or audience_ids is not null then
    new_audience := coalesce(audience, post.audience);
    perform private.check_post_audience(author, new_audience, audience_ids);

    update public.posts as existing
    set audience = new_audience
    where existing.id = post_id;

    delete from public.post_audience_members as member
    where member.post_id = post_id;

    if new_audience = 'selected' then
      insert into public.post_audience_members (post_id, user_id)
      select distinct post_id, member.id
      from unnest(audience_ids) as member(id)
      where exists (
        select 1 from auth.users as account where account.id = member.id
      );
    end if;
  end if;

  if lifetime_minutes is not null then
    perform private.check_post_lifetime(lifetime_minutes);
    if post.created_at + make_interval(mins => lifetime_minutes) <= now() then
      raise exception 'the new lifetime must end in the future'
        using errcode = 'check_violation';
    end if;

    update public.posts as existing
    set expires_at = post.created_at + make_interval(mins => lifetime_minutes)
    where existing.id = post_id;
  end if;
end;
$$;
