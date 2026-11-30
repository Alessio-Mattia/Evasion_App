-- Reports: anyone can report a profile, a post or a message they see. The
-- two of us review them in Supabase Studio; no admin screen for now.
--
-- What happens at once, without a review:
-- - a reported post or message disappears for the person who reported it;
-- - a post reported by 3 different people (BusinessRules
--   .postReportsBeforeHidden) is hidden for everyone but its author, until a
--   review (posts.hidden_at).
-- A reported profile is not hidden: the app offers to block the person.
--
-- A report keeps a copy of what was reported (content), as evidence once the
-- content is gone. It stays when an account is deleted, without that
-- account, and is deleted after a year (BusinessRules.reportRetention), to
-- spot repeat offenders within reason (#38). The file of a post's photo is
-- not kept: it goes with the post.

create type public.report_target as enum ('profile', 'post', 'message');

create type public.report_reason as enum (
  'inappropriate', 'harassment', 'fake_profile', 'spam', 'minor', 'other'
);

-- Set by the reviewers in Studio.
create type public.report_status as enum ('open', 'dismissed', 'actioned');

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  -- Null once the account is deleted.
  reporter_id uuid references auth.users (id) on delete set null,
  reported_user_id uuid references auth.users (id) on delete set null,
  target_type public.report_target not null,
  -- No foreign key: the report outlives the content.
  target_id uuid not null,
  reason public.report_reason not null,
  -- At most 500 characters (BusinessRules.reportDetailsMaxLength).
  details text check (
    details is null or (btrim(details) <> '' and char_length(details) <= 500)
  ),
  -- What was reported, when it was reported.
  content jsonb not null default '{}',
  status public.report_status not null default 'open',
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  review_note text,
  -- Reporting the same thing again changes nothing.
  unique (reporter_id, target_type, target_id)
);

create index reports_target_idx on public.reports (target_type, target_id);
create index reports_status_idx on public.reports (status, created_at);
create index reports_created_at_idx on public.reports (created_at);
create index reports_reported_user_id_idx on public.reports
  (reported_user_id);

alter table public.reports enable row level security;
revoke all on public.reports from anon, authenticated;

-- Written through report_content, read in Studio only: nobody reads reports
-- from the app, not even their own.
create policy "Reports are not accessible from the app"
  on public.reports for all to anon, authenticated
  using (false) with check (false);

-- Set when a post is hidden for everyone pending a review. Not readable nor
-- writable from the app (no column grant): reviewers clear it in Studio to
-- show the post again, or delete the post.
alter table public.posts add column hidden_at timestamptz;

-- Whether the signed-in user reported target_id: it is then hidden for them.
create function private.reported_by_me(
  target_type public.report_target,
  target_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.reports as report
    where report.reporter_id = (select auth.uid())
      and report.target_type = reported_by_me.target_type
      and report.target_id = reported_by_me.target_id
  );
$$;

revoke all on function private.reported_by_me(public.report_target, uuid)
  from public;
grant execute on function private.reported_by_me(public.report_target, uuid)
  to authenticated;

-- Visibility ----------------------------------------------------------------

-- As in create_posts, and a post is hidden from everyone but its author once
-- hidden pending a review, and from whoever reported it. The post policies,
-- posts_public, map_feed and the photos all go through it.
create or replace function private.can_view_post(author uuid, post_id uuid,
  audience public.post_audience)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) = author
    or (
      not exists (
        select 1 from public.posts as hidden
        where hidden.id = can_view_post.post_id
          and hidden.hidden_at is not null
      )
      and not private.reported_by_me('post', post_id)
      and private.can_view_profile(author)
      and case audience
        when 'everyone' then true
        when 'friends' then private.are_friends(author, (select auth.uid()))
        when 'selected' then
          private.are_friends(author, (select auth.uid()))
          and exists (
            select 1
            from public.post_audience_members as member
            where member.post_id = can_view_post.post_id
              and member.user_id = (select auth.uid())
          )
        else false
      end
    );
$$;

-- A message disappears for whoever reported it, also from Realtime.
drop policy "Members can read the messages of their conversations"
  on public.messages;

create policy "Members can read the messages of their conversations"
  on public.messages for select
  to authenticated
  using (
    private.can_read_conversation(conversation_id)
    and not private.reported_by_me('message', id)
  );

-- Reporting -----------------------------------------------------------------

-- Reports target_id, of target_type, for reason, with optional details.
-- Only what the user sees can be reported, never their own content.
--
-- Fails with:
-- - insufficient_privilege for an incomplete profile;
-- - no_data_found when the user cannot see it (or it no longer exists);
-- - check_violation for their own content, or details over 500 characters;
-- - program_limit_exceeded over 20 reports in 24 hours
--   (BusinessRules.reportsPerDayMax).
-- Reporting the same thing again does nothing.
create function public.report_content(
  target_type public.report_target,
  target_id uuid,
  reason public.report_reason,
  details text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_variable
declare
  me uuid := (select auth.uid());
  kept_details text := nullif(btrim(details), '');
  reported uuid;
  copy jsonb;
begin
  if not exists (
    select 1 from public.profiles where id = me and is_complete
  ) then
    raise exception 'the profile must be complete to report'
      using errcode = 'insufficient_privilege';
  end if;

  if kept_details is not null and char_length(kept_details) > 500 then
    raise exception 'report details have at most 500 characters'
      using errcode = 'check_violation';
  end if;

  -- Already reported: it is hidden for the user, and nothing changes.
  if exists (
    select 1 from public.reports as report
    where report.reporter_id = me
      and report.target_type = target_type
      and report.target_id = target_id
  ) then
    return;
  end if;

  if (
    select count(*) from public.reports as report
    where report.reporter_id = me
      and report.created_at > now() - interval '24 hours'
  ) >= 20 then
    raise exception 'too many reports today'
      using errcode = 'program_limit_exceeded';
  end if;

  case target_type
    when 'profile' then
      if target_id <> me and private.can_view_profile(target_id) then
        select profile.id, jsonb_build_object(
            'display_name', profile.display_name,
            'avatar_path', profile.avatar_path,
            'bio', profile.bio,
            'occupation', profile.occupation,
            'university', profile.university
          )
          into reported, copy
        from public.profiles as profile
        where profile.id = target_id;
      elsif target_id = me then
        reported := me;
      end if;
    when 'post' then
      select post.author_id, jsonb_build_object(
          'caption', post.caption,
          'image_path', post.image_path,
          'audience', post.audience,
          'created_at', post.created_at
        )
        into reported, copy
      from public.posts as post
      where post.id = target_id
        and post.expires_at > now()
        and private.can_view_post(post.author_id, post.id, post.audience);
    when 'message' then
      select message.sender_id, jsonb_build_object(
          'body', message.body,
          'conversation_id', message.conversation_id,
          'sent_at', message.created_at
        )
        into reported, copy
      from public.messages as message
      where message.id = target_id
        and message.deleted_at is null
        and private.can_read_conversation(message.conversation_id);
  end case;

  if reported is null then
    raise exception 'nothing to report'
      using errcode = 'no_data_found';
  end if;
  if reported = me then
    raise exception 'a user cannot report themselves'
      using errcode = 'check_violation';
  end if;

  insert into public.reports (reporter_id, reported_user_id, target_type,
    target_id, reason, details, content)
  values (me, reported, target_type, target_id, reason, kept_details, copy)
  on conflict do nothing;

  -- Reported by 3 different people: hidden for everyone pending a review
  -- (BusinessRules.postReportsBeforeHidden).
  if target_type = 'post' and (
    select count(*) from public.reports as report
    where report.target_type = 'post'
      and report.target_id = target_id
      and report.reporter_id is not null
  ) >= 3 then
    update public.posts
    set hidden_at = now()
    where id = target_id and hidden_at is null;
  end if;
end;
$$;

revoke all on function public.report_content(
  public.report_target, uuid, public.report_reason, text
) from public, anon;
grant execute on function public.report_content(
  public.report_target, uuid, public.report_reason, text
) to authenticated;

-- Retention -----------------------------------------------------------------

-- Deletes the reports older than a year (BusinessRules.reportRetention).
create function private.purge_old_reports()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.reports where created_at < now() - interval '1 year';
$$;

revoke all on function private.purge_old_reports() from public;

select cron.schedule(
  'purge-old-reports',
  '30 3 * * *',
  'select private.purge_old_reports()'
);
