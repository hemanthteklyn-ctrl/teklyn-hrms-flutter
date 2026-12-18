begin;

create table public.attendance_tracking_policies (
  workspace_id uuid primary key references public.workspaces(id),
  enabled boolean not null default true,
  track_breaks boolean not null default false,
  max_accuracy_m integer not null default 50 check (max_accuracy_m between 5 and 200)
);

alter table public.attendance_tracking_policies enable row level security;
revoke all on public.attendance_tracking_policies from public, anon, authenticated;
grant select, insert, update, delete on public.attendance_tracking_policies to service_role;

alter table public.attendance_sessions
  add column journey_enabled boolean not null default true,
  add column journey_track_breaks boolean not null default false,
  add column journey_max_accuracy_m integer not null default 50,
  add column journey_ends_at timestamptz;

-- Keep a session's recording rules stable for delayed and offline uploads.
create function public.set_attendance_journey_rules() returns trigger
language plpgsql set search_path = ''
as $$
declare
  v_policy public.attendance_tracking_policies;
  v_zone text;
  v_day jsonb;
begin
  select * into v_policy from public.attendance_tracking_policies where workspace_id = new.workspace_id;
  select public.attendance_timezone(time_zone) into v_zone from public.attendance_worksites where id = new.worksite_id;
  v_day := public.attendance_day_record(new.workspace_id,new.clerk_user_id,new.work_date,new.checked_in_at,v_zone);
  new.journey_enabled := coalesce(v_policy.enabled,true);
  new.journey_track_breaks := coalesce(v_policy.track_breaks,false);
  new.journey_max_accuracy_m := coalesce(v_policy.max_accuracy_m,50);
  new.journey_ends_at := least((v_day->>'checkout_due')::timestamptz,new.checked_in_at+interval '24 hours');
  return new;
end;
$$;

-- The work date trigger runs first.
create trigger attendance_session_z_journey_rules before insert on public.attendance_sessions
for each row execute function public.set_attendance_journey_rules();

update public.attendance_sessions s set
  journey_enabled = coalesce(p.enabled,true),
  journey_track_breaks = coalesce(p.track_breaks,false),
  journey_max_accuracy_m = coalesce(p.max_accuracy_m,50),
  journey_ends_at = least((public.attendance_day_record(s.workspace_id,s.clerk_user_id,s.work_date,s.checked_in_at,
      public.attendance_timezone(w.time_zone))->>'checkout_due')::timestamptz,s.checked_in_at+interval '24 hours')
from public.attendance_worksites w
left join public.attendance_tracking_policies p on p.workspace_id = w.workspace_id
where w.id = s.worksite_id and s.checked_out_at is null;

create table public.attendance_journey_points (
  session_id uuid not null references public.attendance_sessions(id),
  id uuid not null,
  segment_id uuid not null,
  recorded_at timestamptz not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision not null check (accuracy_m between 0 and 200),
  received_at timestamptz not null default clock_timestamp(),
  primary key (session_id,id),
  unique (session_id,recorded_at)
);

alter table public.attendance_journey_points enable row level security;
revoke all on public.attendance_journey_points from public, anon, authenticated;
grant select, delete on public.attendance_journey_points to service_role;

create function public.attendance_journey_context(p_workspace_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_site public.attendance_worksites;
  v_session public.attendance_sessions;
  v_now timestamptz := statement_timestamp();
  v_zone text;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode = '42501'; end if;
  select * into v_session from public.attendance_sessions
    where workspace_id=p_workspace_id and clerk_user_id=v_user and checked_out_at is null;
  select * into v_site from public.attendance_worksites where workspace_id=p_workspace_id and is_active;
  v_zone := public.attendance_timezone(v_site.time_zone);
  return jsonb_build_object('server_now',v_now,'today',timezone(v_zone,v_now)::date,'time_zone',v_zone,
    'utc_offset_seconds',extract(epoch from timezone(v_zone,v_now)-timezone('UTC',v_now))::integer,
    'worksite',case when v_site.id is not null then to_jsonb(v_site) end,
    'active',case when v_session.id is not null then jsonb_build_object(
      'id',v_session.id,'date',v_session.work_date,'check_in',v_session.checked_in_at,
      'ends_at',v_session.journey_ends_at,'enabled',v_session.journey_enabled,
      'on_break',v_session.break_started_at is not null,'track_breaks',v_session.journey_track_breaks,
      'max_accuracy_m',v_session.journey_max_accuracy_m) end);
end;
$$;

create function public.record_attendance_journey_points(p_workspace_id uuid,p_session_id uuid,p_points jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_session public.attendance_sessions;
  v_now timestamptz := statement_timestamp();
  v_accepted jsonb;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode = '42501'; end if;
  if p_points is null or jsonb_typeof(p_points)<>'array' then raise exception 'journey_points_invalid'; end if;
  if jsonb_array_length(p_points)>200 then raise exception 'journey_batch_too_large'; end if;
  -- The same employee lock is used for check-in, breaks, checkout and corrections.
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_session from public.attendance_sessions
    where workspace_id=p_workspace_id and clerk_user_id=v_user and id=p_session_id;
  if not found then raise exception 'attendance_session_unavailable' using errcode = '42501'; end if;
  with points as (
    select * from jsonb_to_recordset(p_points) p(id uuid,segment_id uuid,recorded_at timestamptz,
      latitude double precision,longitude double precision,accuracy_m double precision)
  )
  insert into public.attendance_journey_points(session_id,id,segment_id,recorded_at,latitude,longitude,accuracy_m)
  select p_session_id,p.id,p.segment_id,p.recorded_at,p.latitude,p.longitude,p.accuracy_m
  from points p where v_session.journey_enabled and p.id is not null and p.segment_id is not null
    and p.recorded_at >= v_session.checked_in_at and p.recorded_at <= v_now
    and p.recorded_at < least(v_session.checked_out_at,v_session.journey_ends_at)
    and v_session.journey_ends_at is not null
    and p.latitude between -90 and 90 and p.longitude between -180 and 180
    and p.accuracy_m between 0 and v_session.journey_max_accuracy_m
    and (v_session.journey_track_breaks or not exists (
      select 1 from public.attendance_breaks b where b.session_id=p_session_id
        and p.recorded_at>=b.started_at and p.recorded_at<coalesce(b.ended_at,'infinity'::timestamptz)
    ))
  on conflict do nothing;
  select coalesce(jsonb_agg(id),'[]'::jsonb) into v_accepted from public.attendance_journey_points
    where session_id=p_session_id and id in (select (p->>'id')::uuid from jsonb_array_elements(p_points) p);
  return jsonb_build_object('accepted_ids',v_accepted);
end;
$$;

-- This route is also the source for future claims. Keep its edge criteria in
-- sync with JourneyRoute for the provisional, locally queued route.
create function public.attendance_journey_edges(p_workspace_id uuid,p_user text,p_work_date date)
returns table(point public.attendance_journey_points, metres double precision, moving_seconds double precision)
language sql stable set search_path = ''
as $$
  with ordered as (
    select p as point, lag(p) over w as previous
    from public.attendance_journey_points p
    join public.attendance_sessions s on s.id=p.session_id
    where s.workspace_id=p_workspace_id and s.clerk_user_id=p_user and s.work_date=p_work_date
    window w as (partition by p.session_id order by p.recorded_at,p.id)
  ), edges as (
    select point,
      extract(epoch from (point).recorded_at-(previous).recorded_at)::double precision as seconds,
      12742000 * asin(sqrt(least(1::double precision,
        power(sin(radians((point).latitude-(previous).latitude)/2),2)
        +cos(radians((point).latitude))*cos(radians((previous).latitude))
        *power(sin(radians((point).longitude-(previous).longitude)/2),2)))) as distance,
      (point).segment_id=(previous).segment_id as same_segment,
      (previous).recorded_at as previous_at
    from ordered
  ), accepted as (
    select point,seconds,distance,
      previous_at is not null and same_segment and seconds between 1 and 180
        and distance between 15 and seconds*55
        and not exists (
          select 1 from public.attendance_breaks b join public.attendance_sessions s on s.id=b.session_id
          where b.session_id=(point).session_id and not s.journey_track_breaks
            and b.started_at < (point).recorded_at
            and coalesce(b.ended_at,'infinity'::timestamptz) > previous_at
        ) as connected
    from edges
  )
  select point,case when connected then distance else 0 end,case when connected then seconds else 0 end
  from accepted;
$$;

create function public.attendance_journey(p_workspace_id uuid,p_work_date date default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_context jsonb;
  v_date date;
  v_today date;
  v_zone text;
  v_route jsonb;
  v_distance double precision;
  v_moving double precision;
  v_visits jsonb;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode = '42501'; end if;
  v_context := public.attendance_journey_context(p_workspace_id);
  v_zone := v_context->>'time_zone';
  v_today := (v_context->>'today')::date;
  v_date := coalesce(p_work_date,(v_context#>>'{active,date}')::date,v_today);
  if v_date>v_today or v_date<v_today-89 then raise exception 'journey_date_unavailable'; end if;
  select coalesce(jsonb_agg(to_jsonb(e.point)-'received_at'||jsonb_build_object(
      'local_time',to_char(timezone(v_zone,(e.point).recorded_at),'HH24:MI'))
      order by (e.point).recorded_at,(e.point).id),'[]'::jsonb),
    coalesce(sum(e.metres),0),coalesce(sum(e.moving_seconds),0)
    into v_route,v_distance,v_moving from public.attendance_journey_edges(p_workspace_id,v_user,v_date) e;
  select coalesce(jsonb_agg(jsonb_build_object(
    'title',p.title,'address',p.address,'starts_at',p.starts_at,'completed_at',p.completed_at,
    'local_time',to_char(timezone(v_zone,coalesce(p.completed_at,p.starts_at)),'HH24:MI')
  ) order by p.starts_at),'[]'::jsonb) into v_visits
  from public.attendance_plan_items p where p.workspace_id=p_workspace_id and p.clerk_user_id=v_user
    and p.starts_at >= (v_date::timestamp at time zone v_zone)
    and p.starts_at < ((v_date+1)::timestamp at time zone v_zone);
  return v_context || jsonb_build_object('date',v_date,'points',v_route,'distance_m',v_distance,
    'moving_seconds',v_moving,'visits',v_visits,
    'day',public.attendance_day_record(p_workspace_id,v_user,v_date,statement_timestamp(),v_zone),
    'breaks',(select coalesce(jsonb_agg(jsonb_build_object('session_id',s.id,'start',b.started_at,'end',b.ended_at)),
      '[]'::jsonb) from public.attendance_breaks b join public.attendance_sessions s on s.id=b.session_id
      where s.workspace_id=p_workspace_id and s.clerk_user_id=v_user and s.work_date=v_date and not s.journey_track_breaks));
end;
$$;

revoke all on function public.set_attendance_journey_rules(),public.attendance_journey_edges(uuid,text,date)
  from public, anon, authenticated;
revoke all on function public.attendance_journey_context(uuid),public.record_attendance_journey_points(uuid,uuid,jsonb),
  public.attendance_journey(uuid,date) from public, anon, authenticated;
grant execute on function public.attendance_journey_context(uuid),public.record_attendance_journey_points(uuid,uuid,jsonb),
  public.attendance_journey(uuid,date) to authenticated;

commit;
