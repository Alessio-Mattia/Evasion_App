-- A post for a list of friends that names someone who is not, or no longer,
-- a friend of the author now fails with insufficient_privilege (42501, in
-- the app PermissionDeniedFailure), no longer check_violation: the app can
-- tell it apart from a place too far, and say that one of the people chosen
-- is no longer a friend. A list that is empty, holds a null, or comes with
-- another audience still fails with check_violation, as a malformed request.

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
    if exists (
      select 1 from unnest(audience_ids) as member(id)
      where not private.are_friends(author, member.id)
    ) then
      raise exception 'a selected audience can only list friends'
        using errcode = 'insufficient_privilege';
    end if;
  elsif coalesce(cardinality(audience_ids), 0) > 0 then
    raise exception 'audience_ids is only for a selected audience'
      using errcode = 'check_violation';
  end if;
end;
$$;
