begin;

create table public.attendance_worksites (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id),
  name text not null check (length(trim(name)) > 0),
  address text,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  radius_m double precision not null check (radius_m between 1 and 50000),
  max_accuracy_m double precision not null check (max_accuracy_m between 1 and 10000),
  max_fix_age_seconds integer not null default 120 check (max_fix_age_seconds between 15 and 600),
  time_zone text not null default 'UTC',
  selfie_required boolean not null default false,
  is_active boolean not null default true,
  unique (workspace_id, id)
);

create unique index attendance_one_active_worksite
  on public.attendance_worksites(workspace_id) where is_active;

create table public.attendance_sessions (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  worksite_id uuid not null,
  clerk_user_id text not null,
  request_id uuid not null,
  checked_in_at timestamptz not null default clock_timestamp(),
  checked_out_at timestamptz,
  break_started_at timestamptz,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision not null check (accuracy_m between 0 and 10000),
  distance_m double precision not null check (distance_m >= 0),
  fix_at timestamptz not null,
  note text check (length(note) <= 500),
  evidence_path text,
  foreign key (workspace_id, worksite_id) references public.attendance_worksites(workspace_id, id),
  foreign key (workspace_id, clerk_user_id) references public.workspace_memberships(workspace_id, clerk_user_id),
  unique (workspace_id, clerk_user_id, request_id),
  check (checked_out_at is null or checked_out_at >= checked_in_at)
);

create unique index attendance_one_active_session
  on public.attendance_sessions(clerk_user_id) where checked_out_at is null;

create table public.remote_check_in_requests (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  worksite_id uuid not null,
  clerk_user_id text not null,
  request_id uuid not null,
  requested_at timestamptz not null default clock_timestamp(),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reason text not null check (length(trim(reason)) between 3 and 500),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision not null check (accuracy_m between 0 and 10000),
  distance_m double precision not null check (distance_m >= 0),
  fix_at timestamptz not null,
  foreign key (workspace_id, worksite_id) references public.attendance_worksites(workspace_id, id),
  foreign key (workspace_id, clerk_user_id) references public.workspace_memberships(workspace_id, clerk_user_id),
  unique (workspace_id, clerk_user_id, request_id)
);

create unique index attendance_one_pending_remote
  on public.remote_check_in_requests(workspace_id, clerk_user_id) where status = 'pending';

create table public.attendance_plan_items (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  clerk_user_id text not null,
  title text not null check (length(trim(title)) > 0),
  address text,
  starts_at timestamptz not null,
  completed_at timestamptz,
  foreign key (workspace_id, clerk_user_id) references public.workspace_memberships(workspace_id, clerk_user_id)
);

create index attendance_plan_for_employee
  on public.attendance_plan_items(workspace_id, clerk_user_id, starts_at);

alter table public.attendance_worksites enable row level security;
alter table public.attendance_sessions enable row level security;
alter table public.remote_check_in_requests enable row level security;
alter table public.attendance_plan_items enable row level security;
revoke all on public.attendance_worksites, public.attendance_sessions,
  public.remote_check_in_requests, public.attendance_plan_items from public, anon, authenticated;
grant select, insert, update, delete on public.attendance_worksites, public.attendance_sessions,
  public.remote_check_in_requests, public.attendance_plan_items to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('attendance-selfies', 'attendance-selfies', false, 5242880, array['image/jpeg'])
on conflict (id) do nothing;

create policy "Employee can upload their attendance evidence"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'attendance-selfies'
  and name ~ '^[0-9a-f-]{36}/user_[A-Za-z0-9_-]+/[0-9a-f-]{36}\.jpg$'
  and case
    when split_part(name, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then split_part(name, '/', 2) =
      public.verified_workspace_member(split_part(name, '/', 1)::uuid)
    else false
  end
);

create function public.attendance_dashboard(p_workspace_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_now timestamptz := statement_timestamp();
  v_site public.attendance_worksites;
  v_session public.attendance_sessions;
  v_remote public.remote_check_in_requests;
  v_plan jsonb;
  v_tz text;
  v_day timestamp;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode = '42501'; end if;
  select * into v_site from public.attendance_worksites
    where workspace_id = p_workspace_id and is_active;
  select name into v_tz from pg_catalog.pg_timezone_names
    where name = coalesce(v_site.time_zone, 'UTC');
  v_tz := coalesce(v_tz, 'UTC');
  v_day := date_trunc('day', timezone(v_tz, v_now));
  select * into v_session from public.attendance_sessions
    where workspace_id = p_workspace_id and clerk_user_id = v_user and checked_out_at is null;
  select * into v_remote from public.remote_check_in_requests
    where workspace_id = p_workspace_id and clerk_user_id = v_user
      and status = 'pending';
  select coalesce(jsonb_agg(to_jsonb(items) order by starts_at), '[]'::jsonb) into v_plan
    from (
      select id, title, address, starts_at, completed_at
      from public.attendance_plan_items
      where workspace_id = p_workspace_id and clerk_user_id = v_user
        and starts_at >= v_day at time zone v_tz
        and starts_at < (v_day + interval '1 day') at time zone v_tz
      order by starts_at limit 100
    ) items;
  return jsonb_build_object(
    'server_now', v_now,
    'worksite', case when v_site.id is not null then to_jsonb(v_site) end,
    'session', case when v_session.id is not null then to_jsonb(v_session) end,
    'session_site_name', (select name from public.attendance_worksites where id = v_session.worksite_id),
    'plan', v_plan, 'remote', case when v_remote.id is not null then to_jsonb(v_remote) end
  );
end;
$$;

create function public.submit_attendance_check_in(
  p_workspace_id uuid, p_worksite_id uuid, p_request_id uuid,
  p_latitude double precision, p_longitude double precision,
  p_accuracy_m double precision, p_fix_at timestamptz,
  p_remote boolean default false, p_note text default null
)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_now timestamptz;
  v_site public.attendance_worksites;
  v_session public.attendance_sessions;
  v_remote public.remote_check_in_requests;
  v_distance double precision;
  v_path text;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode = '42501'; end if;
  if p_request_id is null or p_remote is null then raise exception 'invalid_request'; end if;
  -- The same employee cannot open competing sessions, even across workspaces.
  perform pg_advisory_xact_lock(hashtextextended(v_user, 0));
  if p_remote then
    select * into v_remote from public.remote_check_in_requests
      where workspace_id = p_workspace_id and clerk_user_id = v_user
        and (request_id = p_request_id or status = 'pending')
      order by (request_id = p_request_id) desc limit 1;
    if found then return jsonb_build_object('remote', to_jsonb(v_remote)); end if;
  else
    select * into v_session from public.attendance_sessions
      where workspace_id = p_workspace_id and clerk_user_id = v_user and request_id = p_request_id;
    if found then return jsonb_build_object(
      'session', to_jsonb(v_session), 'site_name',
      (select name from public.attendance_worksites where id = v_session.worksite_id)
    ); end if;
  end if;

  select * into v_session from public.attendance_sessions
    where clerk_user_id = v_user and checked_out_at is null;
  if found then
    if v_session.workspace_id <> p_workspace_id or p_remote then
      raise exception 'employee_already_on_duty';
    end if;
    return jsonb_build_object(
      'session', to_jsonb(v_session), 'site_name',
      (select name from public.attendance_worksites where id = v_session.worksite_id)
    );
  end if;

  select * into v_site from public.attendance_worksites
    where workspace_id = p_workspace_id and id = p_worksite_id and is_active for share;
  if not found then raise exception 'worksite_unavailable'; end if;

  v_now := clock_timestamp();
  if (p_latitude between -90 and 90 and p_longitude between -180 and 180
      and p_accuracy_m between 0 and v_site.max_accuracy_m
      and p_fix_at between v_now - make_interval(secs => v_site.max_fix_age_seconds)
        and v_now + interval '10 seconds') is not true then
    raise exception 'location_too_weak_or_stale';
  end if;

  v_distance := 12742000 * asin(sqrt(least(1.0, greatest(0.0,
    power(sin(radians(p_latitude - v_site.latitude) / 2), 2)
    + cos(radians(v_site.latitude)) * cos(radians(p_latitude))
      * power(sin(radians(p_longitude - v_site.longitude) / 2), 2)))));
  if p_remote then
    if v_distance <= v_site.radius_m then raise exception 'inside_worksite'; end if;
    insert into public.remote_check_in_requests (
      workspace_id, worksite_id, clerk_user_id, request_id, reason,
      latitude, longitude, accuracy_m, distance_m, fix_at
    ) values (
      p_workspace_id, v_site.id, v_user, p_request_id, trim(p_note),
      p_latitude, p_longitude, p_accuracy_m, v_distance, p_fix_at
    ) returning * into v_remote;
    return jsonb_build_object('remote', to_jsonb(v_remote));
  end if;

  if v_distance > v_site.radius_m then raise exception 'outside_worksite'; end if;
  if v_site.selfie_required then
    v_path := p_workspace_id::text || '/' || v_user || '/' || p_request_id::text || '.jpg';
    if not exists (select 1 from storage.objects
      where bucket_id = 'attendance-selfies' and name = v_path) then
      raise exception 'selfie_required';
    end if;
  end if;
  insert into public.attendance_sessions (
    workspace_id, worksite_id, clerk_user_id, request_id, checked_in_at, latitude,
    longitude, accuracy_m, distance_m, fix_at, note, evidence_path
  ) values (
    p_workspace_id, v_site.id, v_user, p_request_id, v_now, p_latitude,
    p_longitude, p_accuracy_m, v_distance, p_fix_at, nullif(trim(p_note), ''), v_path
  ) returning * into v_session;
  return jsonb_build_object('session', to_jsonb(v_session), 'site_name', v_site.name);
end;
$$;

create function public.update_attendance_session(
  p_workspace_id uuid, p_session_id uuid, p_action text
)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode = '42501'; end if;
  if p_action is null or p_action not in ('break', 'resume', 'checkout') then
    raise exception 'invalid_session_action';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user, 0));
  update public.attendance_sessions set
    break_started_at = case p_action when 'break' then coalesce(break_started_at, clock_timestamp()) else null end,
    checked_out_at = case p_action when 'checkout' then clock_timestamp() else checked_out_at end
  where workspace_id = p_workspace_id and clerk_user_id = v_user
    and id = p_session_id and checked_out_at is null;
end;
$$;

revoke all on function public.attendance_dashboard(uuid) from public, anon, authenticated;
revoke all on function public.submit_attendance_check_in(uuid, uuid, uuid, double precision, double precision, double precision, timestamptz, boolean, text) from public, anon, authenticated;
revoke all on function public.update_attendance_session(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.attendance_dashboard(uuid) to authenticated;
grant execute on function public.submit_attendance_check_in(uuid, uuid, uuid, double precision, double precision, double precision, timestamptz, boolean, text) to authenticated;
grant execute on function public.update_attendance_session(uuid, uuid, text) to authenticated;

commit;
