begin;

create table public.attendance_shifts (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id),
  name text not null check (length(trim(name)) > 0),
  effective_from date not null,
  starts_at time not null,
  ends_at time not null,
  weekdays smallint[] not null default '{1,2,3,4,5}' check (
    cardinality(weekdays) > 0 and weekdays <@ array[1,2,3,4,5,6,7]::smallint[]
    and array_position(weekdays, null) is null
  ),
  grace_minutes integer not null default 0 check (grace_minutes between 0 and 240),
  break_minutes integer not null default 0 check (break_minutes between 0 and 240),
  checkout_grace_minutes integer not null default 0 check (checkout_grace_minutes between 0 and 240),
  unique (workspace_id, effective_from),
  check (starts_at <> ends_at and starts_at < time '24:00' and ends_at < time '24:00')
);

create table public.attendance_holidays (
  workspace_id uuid not null references public.workspaces(id),
  holiday_on date not null,
  name text not null check (length(trim(name)) > 0),
  description text,
  primary key (workspace_id, holiday_on)
);

create table public.attendance_leave_records (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  clerk_user_id text not null,
  title text not null check (length(trim(title)) > 0),
  starts_on date not null,
  ends_on date not null check (ends_on >= starts_on),
  status text not null check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  foreign key (workspace_id, clerk_user_id)
    references public.workspace_memberships(workspace_id, clerk_user_id)
);

create table public.attendance_reviewers (
  workspace_id uuid not null,
  clerk_user_id text not null,
  primary key (workspace_id, clerk_user_id),
  foreign key (workspace_id, clerk_user_id)
    references public.workspace_memberships(workspace_id, clerk_user_id)
);

create function public.attendance_timezone(p_zone text) returns text
language sql stable set search_path = ''
as $$
  select coalesce((select name from pg_catalog.pg_timezone_names where name = p_zone), 'UTC');
$$;

alter table public.attendance_sessions add column work_date date;
alter table public.attendance_sessions add column checkout_note text check (length(checkout_note) <= 500);
update public.attendance_sessions s set work_date = timezone(public.attendance_timezone(w.time_zone), s.checked_in_at)::date
from public.attendance_worksites w where w.id = s.worksite_id;
alter table public.attendance_sessions alter column work_date set not null;
create index attendance_employee_dates
  on public.attendance_sessions(workspace_id, clerk_user_id, work_date);

create function public.set_attendance_work_date() returns trigger
language plpgsql set search_path = ''
as $$
begin
  new.work_date := timezone(public.attendance_timezone(
    (select time_zone from public.attendance_worksites where id = new.worksite_id)
  ), new.checked_in_at)::date;
  return new;
end;
$$;
create trigger attendance_session_work_date before insert on public.attendance_sessions
for each row execute function public.set_attendance_work_date();

create table public.attendance_breaks (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.attendance_sessions(id),
  kind text not null check (kind in ('lunch', 'tea', 'personal', 'unspecified')),
  started_at timestamptz not null,
  ended_at timestamptz check (ended_at >= started_at)
);
create unique index attendance_one_open_break on public.attendance_breaks(session_id)
where ended_at is null;
create index attendance_break_timeline on public.attendance_breaks(session_id, started_at);

insert into public.attendance_breaks(session_id, kind, started_at)
select id, 'unspecified', greatest(break_started_at, checked_in_at)
from public.attendance_sessions where break_started_at is not null and checked_out_at is null;

create table public.attendance_workday_actions (
  session_id uuid not null references public.attendance_sessions(id),
  request_id uuid not null,
  action text not null check (action in ('start_break', 'end_break', 'checkout')),
  primary key (session_id, request_id)
);

create table public.attendance_corrections (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  clerk_user_id text not null,
  request_key uuid not null,
  session_id uuid references public.attendance_sessions(id),
  work_date date not null,
  kind text not null check (kind in ('wrong_check_in', 'missed_checkout', 'remote_work', 'missing_check_in')),
  proposed_in timestamptz not null,
  proposed_out timestamptz not null,
  reason text not null check (length(trim(reason)) between 3 and 1000),
  proof_path text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_at timestamptz not null default clock_timestamp(),
  decided_at timestamptz,
  reviewer_id text,
  decision_note text check (length(decision_note) <= 500),
  foreign key (workspace_id, clerk_user_id)
    references public.workspace_memberships(workspace_id, clerk_user_id),
  unique (workspace_id, clerk_user_id, request_key),
  check (proposed_out > proposed_in and proposed_out - proposed_in <= interval '24 hours')
);
create unique index attendance_one_pending_correction
  on public.attendance_corrections(workspace_id, clerk_user_id, work_date) where status = 'pending';
create index attendance_correction_for_day
  on public.attendance_corrections(workspace_id, clerk_user_id, work_date, decided_at desc);

alter table public.attendance_shifts enable row level security;
alter table public.attendance_holidays enable row level security;
alter table public.attendance_leave_records enable row level security;
alter table public.attendance_reviewers enable row level security;
alter table public.attendance_breaks enable row level security;
alter table public.attendance_workday_actions enable row level security;
alter table public.attendance_corrections enable row level security;
revoke all on public.attendance_shifts, public.attendance_holidays, public.attendance_leave_records,
  public.attendance_reviewers, public.attendance_breaks, public.attendance_workday_actions,
  public.attendance_corrections from public, anon, authenticated;
grant select, insert, update, delete on public.attendance_shifts, public.attendance_holidays,
  public.attendance_leave_records, public.attendance_reviewers to service_role;
grant select on public.attendance_breaks, public.attendance_corrections to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('attendance-correction-proofs','attendance-correction-proofs',false,5242880,
  array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create function public.attendance_proof_access(p_path text, p_upload boolean)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare
  v_space uuid;
  v_user text;
begin
  if p_path !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/user_[A-Za-z0-9_-]+/[0-9a-f-]{36}\.(pdf|jpg|png|webp)$'
    then return false; end if;
  v_space := split_part(p_path,'/',1)::uuid;
  v_user := public.verified_workspace_member(v_space);
  if v_user is null then return false; end if;
  if p_upload then return split_part(p_path,'/',2) = v_user; end if;
  return exists (
    select 1 from public.attendance_corrections c
    where c.workspace_id = v_space and c.proof_path = p_path
      and (c.clerk_user_id = v_user or exists (select 1 from public.attendance_reviewers
        where workspace_id = v_space and clerk_user_id = v_user))
  );
end;
$$;
revoke all on function public.attendance_proof_access(text,boolean) from public, anon, authenticated;
grant execute on function public.attendance_proof_access(text,boolean) to authenticated;

create policy "Attendance correction evidence upload" on storage.objects
for insert to authenticated with check (
  bucket_id = 'attendance-correction-proofs' and public.attendance_proof_access(name,true)
);
create policy "Attendance correction evidence review" on storage.objects
for select to authenticated using (
  bucket_id = 'attendance-correction-proofs' and public.attendance_proof_access(name,false)
);

-- The official workday projection retains the original punches as audit data.
create function public.attendance_effective_sessions(p_workspace uuid, p_user text)
returns table (session_id uuid, work_date date, checked_in timestamptz, checked_out timestamptz,
  site_name text, adjusted boolean)
language sql stable set search_path = ''
as $$
  select s.id, s.work_date, coalesce(c.proposed_in,s.checked_in_at),
    coalesce(c.proposed_out,s.checked_out_at), w.name, c.id is not null
  from public.attendance_sessions s
  join public.attendance_worksites w on w.id=s.worksite_id
  left join lateral (
    select id, proposed_in, proposed_out from public.attendance_corrections
    where workspace_id=p_workspace and clerk_user_id=p_user and session_id=s.id and status='approved'
    order by decided_at desc, id desc limit 1
  ) c on true
  where s.workspace_id=p_workspace and s.clerk_user_id=p_user
  union all
  select null::uuid, c.work_date, c.proposed_in, c.proposed_out, null::text, true
  from (
    select distinct on (work_date) work_date, proposed_in, proposed_out
    from public.attendance_corrections
    where workspace_id=p_workspace and clerk_user_id=p_user and session_id is null and status='approved'
    order by work_date, decided_at desc, id desc
  ) c;
$$;

create function public.attendance_day_record(p_workspace uuid, p_user text, p_date date, p_now timestamptz, p_zone text)
returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_shift public.attendance_shifts;
  v_holiday public.attendance_holidays;
  v_leave public.attendance_leave_records;
  v_start timestamptz;
  v_end timestamptz;
  v_checkout_due timestamptz;
  v_first timestamptz;
  v_last timestamptz;
  v_work bigint;
  v_break bigint;
  v_open boolean;
  v_active_break jsonb;
  v_sessions jsonb;
  v_timeline jsonb;
  v_status text;
begin
  select * into v_shift from public.attendance_shifts
    where workspace_id=p_workspace and effective_from<=p_date order by effective_from desc limit 1;
  if extract(isodow from p_date)::smallint=any(v_shift.weekdays) then
    v_start := (p_date + v_shift.starts_at) at time zone p_zone;
    v_end := (p_date + v_shift.ends_at
       + case when v_shift.ends_at < v_shift.starts_at then interval '1 day' else interval '0' end) at time zone p_zone;
  end if;
  v_checkout_due := coalesce(v_end+make_interval(mins=>v_shift.checkout_grace_minutes),
    ((p_date+1)::timestamp at time zone p_zone));
  select * into v_holiday from public.attendance_holidays where workspace_id=p_workspace and holiday_on=p_date;
  select * into v_leave from public.attendance_leave_records
    where workspace_id=p_workspace and clerk_user_id=p_user and status='approved'
      and p_date between starts_on and ends_on order by starts_on desc,id limit 1;

  with sessions as materialized (
    select * from public.attendance_effective_sessions(p_workspace,p_user) where work_date=p_date
  ), windows as (
    select s.*, floor(greatest(0,extract(epoch from coalesce(s.checked_out,p_now)-s.checked_in)))::bigint as total,
      coalesce((select sum(floor(extract(epoch from
        least(coalesce(b.ended_at,p_now),coalesce(s.checked_out,p_now))-greatest(b.started_at,s.checked_in))))
        from public.attendance_breaks b where b.session_id=s.session_id
          and b.started_at < coalesce(s.checked_out,p_now)
          and coalesce(b.ended_at,p_now) > s.checked_in),0)::bigint as break_seconds
    from sessions s
  )
  select min(checked_in), max(checked_out), coalesce(sum(total-break_seconds),0),
    coalesce(sum(break_seconds),0), coalesce(bool_or(checked_out is null),false),
    coalesce(jsonb_agg(jsonb_build_object('id',session_id,'in',checked_in,'out',checked_out,
      'site',site_name,'adjusted',adjusted,
      'local_in',to_char(timezone(p_zone,checked_in),'HH24:MI'),
      'overnight',timezone(p_zone,checked_out)::date > timezone(p_zone,checked_in)::date,
      'local_out',to_char(timezone(p_zone,checked_out),'HH24:MI')) order by checked_in),'[]'::jsonb),
    coalesce((select jsonb_agg(jsonb_build_object('label',label,'at',at,
      'local_time',to_char(timezone(p_zone,at),'HH24:MI')) order by at,label)
      from (
        select case when adjusted then 'Recorded check-in' else 'Checked in' end as label,checked_in as at from sessions
        union all select case when adjusted then 'Recorded check-out' else 'Checked out' end,checked_out
          from sessions where checked_out is not null
        union all select initcap(b.kind) || ' break started',b.started_at from sessions s
          join public.attendance_breaks b on b.session_id=s.session_id
          where b.started_at between s.checked_in and coalesce(s.checked_out,p_now)
        union all select initcap(b.kind) || ' break ended',b.ended_at from sessions s
          join public.attendance_breaks b on b.session_id=s.session_id
          where b.ended_at between s.checked_in and coalesce(s.checked_out,p_now)
        union all select 'Visit completed: ' || title,completed_at from public.attendance_plan_items
          where workspace_id=p_workspace and clerk_user_id=p_user and completed_at is not null
            and completed_at >= (p_date::timestamp at time zone p_zone)
            and completed_at < ((p_date+1)::timestamp at time zone p_zone)
      ) events),'[]'::jsonb)
  into v_first,v_last,v_work,v_break,v_open,v_sessions,v_timeline
  from windows;

  select jsonb_build_object('id',b.id,'kind',b.kind,'started_at',b.started_at)
  into v_active_break from public.attendance_breaks b join public.attendance_sessions s on s.id=b.session_id
  where s.workspace_id=p_workspace and s.clerk_user_id=p_user and s.work_date=p_date
    and s.checked_out_at is null and b.ended_at is null;

  v_status := case
    when v_first is not null and v_start is not null
      and v_first > v_start + make_interval(mins=>v_shift.grace_minutes) then 'late'
    when v_first is not null then 'present'
    when v_holiday.holiday_on is not null then 'holiday'
    when v_leave.id is not null then 'leave'
    when v_start is null then 'off'
    when p_date >= timezone(p_zone,p_now)::date then 'scheduled'
    else 'absent' end;
  return jsonb_build_object(
    'date',p_date,'status',v_status,'first_in',v_first,'last_out',case when not v_open then v_last end,
    'local_in',to_char(timezone(p_zone,v_first),'HH24:MI'),
    'local_out',case when not v_open then to_char(timezone(p_zone,v_last),'HH24:MI') end,
    'open',v_open,'work_seconds',v_work,'break_seconds',v_break,
    'missed_checkout',v_open and p_now>=v_checkout_due,'checkout_due',v_checkout_due,
    'shift_end',v_end,'shift',case when v_shift.id is not null then to_jsonb(v_shift) end,
    'holiday',v_holiday.name,'leave',v_leave.title,'active_break',v_active_break,'sessions',v_sessions,
    'timeline',v_timeline,
    'correction',(select jsonb_build_object('id',id,'status',status,'kind',kind,
      'decision_note',decision_note) from public.attendance_corrections
      where workspace_id=p_workspace and clerk_user_id=p_user and work_date=p_date
      order by requested_at desc,id desc limit 1)
  );
end;
$$;

alter function public.attendance_dashboard(uuid) rename to attendance_dashboard_check_in;
revoke all on function public.attendance_dashboard_check_in(uuid) from public, anon, authenticated;

create function public.attendance_dashboard(p_workspace_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_base jsonb := public.attendance_dashboard_check_in(p_workspace_id);
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_now timestamptz := (v_base->>'server_now')::timestamptz;
  v_zone text := public.attendance_timezone(v_base#>>'{worksite,time_zone}');
  v_date date := timezone(v_zone,v_now)::date;
  v_active_date date := (v_base#>>'{session,work_date}')::date;
begin
  return v_base || jsonb_build_object(
    'day',public.attendance_day_record(p_workspace_id,v_user,v_date,v_now,v_zone),
    'active_day',case when v_active_date is not null then
      public.attendance_day_record(p_workspace_id,v_user,v_active_date,v_now,v_zone) end
  );
end;
$$;

create function public.attendance_month(p_workspace_id uuid, p_month date default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_now timestamptz := statement_timestamp();
  v_zone text := public.attendance_timezone((select time_zone from public.attendance_worksites
    where workspace_id=p_workspace_id and is_active));
  v_today date := timezone(v_zone,v_now)::date;
  v_start date := date_trunc('month',coalesce(p_month,v_today)::timestamp)::date;
  v_days jsonb;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  if not isfinite(v_start) or v_start<date '1900-01-01' or v_start>date '2200-01-01'
    then raise exception 'invalid_month'; end if;
  select jsonb_agg(public.attendance_day_record(p_workspace_id,v_user,day::date,v_now,v_zone) order by day)
    into v_days from generate_series(v_start::timestamp,v_start+interval '1 month - 1 day',interval '1 day') day;
  return jsonb_build_object('month',v_start,'today',v_today,'time_zone',v_zone,'days',v_days,
    'shift',(select to_jsonb(s) from public.attendance_shifts s where workspace_id=p_workspace_id
      and effective_from<=v_today order by effective_from desc limit 1),
    'holidays',(select coalesce(jsonb_agg(to_jsonb(h) order by holiday_on),'[]'::jsonb) from (
      select holiday_on,name,description from public.attendance_holidays
      where workspace_id=p_workspace_id and holiday_on>=v_today order by holiday_on limit 100
    ) h)
  );
end;
$$;

create function public.mutate_attendance_workday(p_workspace_id uuid,p_session_id uuid,p_request_id uuid,
  p_action text,p_break_kind text default null,p_break_id uuid default null,p_note text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_session public.attendance_sessions;
  v_now timestamptz;
  v_break_id uuid;
  v_previous text;
  v_zone text;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  if p_request_id is null or p_action is null or p_action not in ('start_break','end_break','checkout')
    then raise exception 'invalid_workday_action'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_session from public.attendance_sessions where id=p_session_id
    and workspace_id=p_workspace_id and clerk_user_id=v_user for update;
  if not found then raise exception 'attendance_session_unavailable' using errcode='42501'; end if;
  select action into v_previous from public.attendance_workday_actions
    where session_id=p_session_id and request_id=p_request_id;
  if v_previous is not null and v_previous<>p_action then raise exception 'request_key_conflict'; end if;
  v_now := clock_timestamp();
  if v_previous is null then
    if v_session.checked_out_at is not null and p_action<>'checkout' then raise exception 'session_closed'; end if;
    if v_session.checked_out_at is null then
      case p_action
      when 'start_break' then
        if p_break_kind is null or p_break_kind not in ('lunch','tea','personal','unspecified')
          then raise exception 'invalid_break_kind'; end if;
        insert into public.attendance_breaks(session_id,kind,started_at)
          values(p_session_id,p_break_kind,v_now) on conflict (session_id) where ended_at is null do nothing;
        update public.attendance_sessions set break_started_at=(select started_at from public.attendance_breaks
          where session_id=p_session_id and ended_at is null) where id=p_session_id;
      when 'end_break' then
        if p_break_id is null then raise exception 'break_required'; end if;
        update public.attendance_breaks set ended_at=v_now
          where session_id=p_session_id and id=p_break_id and ended_at is null returning id into v_break_id;
        if v_break_id is not null then
          update public.attendance_sessions set break_started_at=null where id=p_session_id;
        end if;
      when 'checkout' then
        update public.attendance_breaks set ended_at=v_now where session_id=p_session_id and ended_at is null;
        update public.attendance_sessions set checked_out_at=v_now, break_started_at=null,
          checkout_note=nullif(trim(p_note),'') where id=p_session_id;
      end case;
    end if;
    insert into public.attendance_workday_actions values(p_session_id,p_request_id,p_action);
  end if;
  v_zone := public.attendance_timezone((select time_zone from public.attendance_worksites where id=v_session.worksite_id));
  return public.attendance_day_record(p_workspace_id,v_user,v_session.work_date,v_now,v_zone);
end;
$$;

-- Preserve the Flow 04 RPC for existing builds and have it write to the same ledger.
create or replace function public.update_attendance_session(p_workspace_id uuid,p_session_id uuid,p_action text)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_break uuid;
begin
  if not exists(select 1 from public.attendance_sessions where id=p_session_id
    and workspace_id=p_workspace_id and clerk_user_id=public.verified_workspace_member(p_workspace_id))
    then return; end if;
  if p_action='resume' then
    select b.id into v_break from public.attendance_breaks b join public.attendance_sessions s on s.id=b.session_id
    where s.id=p_session_id and s.workspace_id=p_workspace_id
      and s.clerk_user_id=public.verified_workspace_member(p_workspace_id) and b.ended_at is null;
    if v_break is null then return; end if;
  end if;
  perform public.mutate_attendance_workday(p_workspace_id,p_session_id,gen_random_uuid(),
    case p_action when 'break' then 'start_break' when 'resume' then 'end_break' else p_action end,
    'unspecified',v_break,null);
end;
$$;

create function public.submit_attendance_correction(
  p_workspace_id uuid,p_request_key uuid,p_work_date date,p_session_id uuid,p_kind text,
  p_in time,p_out time,p_out_next_day boolean,p_reason text,p_proof_extension text default null
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_zone text;
  v_site uuid;
  v_path text;
  v_request public.attendance_corrections;
  v_in timestamptz;
  v_out timestamptz;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_request from public.attendance_corrections where workspace_id=p_workspace_id
    and clerk_user_id=v_user and request_key=p_request_key;
  if found then return to_jsonb(v_request); end if;
  if p_request_key is null or p_work_date is null or not isfinite(p_work_date) or p_in is null
    or p_out is null or p_in>=time '24:00' or p_out>=time '24:00' or p_out_next_day is null
    then raise exception 'invalid_correction_times'; end if;
  if p_session_id is not null then
    select worksite_id into v_site from public.attendance_sessions where id=p_session_id
      and workspace_id=p_workspace_id and clerk_user_id=v_user and work_date=p_work_date;
    if not found then raise exception 'attendance_session_unavailable' using errcode='42501'; end if;
  else
    if exists(select 1 from public.attendance_sessions where workspace_id=p_workspace_id
      and clerk_user_id=v_user and work_date=p_work_date) then raise exception 'select_attendance_session'; end if;
    select id into v_site from public.attendance_worksites where workspace_id=p_workspace_id and is_active;
  end if;
  v_zone := public.attendance_timezone((select time_zone from public.attendance_worksites where id=v_site));
  v_in := (p_work_date+p_in) at time zone v_zone;
  v_out := (p_work_date+case when p_out_next_day then 1 else 0 end+p_out) at time zone v_zone;
  if v_out<=v_in or v_out-v_in>interval '24 hours' or v_out>clock_timestamp()
    then raise exception 'invalid_correction_times'; end if;
  if p_proof_extension is not null then
    if p_proof_extension not in ('pdf','jpg','png','webp') then raise exception 'invalid_proof'; end if;
    v_path := p_workspace_id::text||'/'||v_user||'/'||p_request_key::text||'.'||p_proof_extension;
    if not exists(select 1 from storage.objects where bucket_id='attendance-correction-proofs' and name=v_path)
      then raise exception 'proof_missing'; end if;
  end if;
  if exists(select 1 from public.attendance_corrections where workspace_id=p_workspace_id
    and clerk_user_id=v_user and work_date=p_work_date and status='pending')
    then raise exception 'correction_already_pending'; end if;
  insert into public.attendance_corrections(workspace_id,clerk_user_id,request_key,session_id,
    work_date,kind,proposed_in,proposed_out,reason,proof_path)
  values(p_workspace_id,v_user,p_request_key,p_session_id,p_work_date,p_kind,v_in,v_out,trim(p_reason),v_path)
  returning * into v_request;
  return to_jsonb(v_request);
end;
$$;

create function public.pending_attendance_corrections(p_workspace_id uuid)
returns setof public.attendance_corrections language plpgsql stable security definer set search_path = ''
as $$
declare v_reviewer text := public.verified_workspace_member(p_workspace_id);
begin
  if not exists(select 1 from public.attendance_reviewers where workspace_id=p_workspace_id and clerk_user_id=v_reviewer)
    then raise exception 'attendance_review_denied' using errcode='42501'; end if;
  return query select * from public.attendance_corrections where workspace_id=p_workspace_id
    and status='pending' and clerk_user_id<>v_reviewer order by requested_at;
end;
$$;

create function public.decide_attendance_correction(
  p_workspace_id uuid,p_correction_id uuid,p_approve boolean,p_note text default null
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_reviewer text := public.verified_workspace_member(p_workspace_id);
  v_target text;
  v_request public.attendance_corrections;
  v_session public.attendance_sessions;
  v_zone text;
  v_now timestamptz;
begin
  if p_approve is null or not exists(select 1 from public.attendance_reviewers
    where workspace_id=p_workspace_id and clerk_user_id=v_reviewer)
    then raise exception 'attendance_review_denied' using errcode='42501'; end if;
  select clerk_user_id into v_target from public.attendance_corrections
    where workspace_id=p_workspace_id and id=p_correction_id;
  if v_target is null or v_target=v_reviewer then raise exception 'attendance_review_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_target,0));
  select * into v_request from public.attendance_corrections
    where workspace_id=p_workspace_id and id=p_correction_id for update;
  if v_request.status<>'pending' then return to_jsonb(v_request); end if;
  v_now := clock_timestamp();
  if p_approve then
    if public.verified_workspace_member(p_workspace_id) is distinct from v_reviewer
      or not exists(select 1 from public.workspace_memberships where workspace_id=p_workspace_id
        and clerk_user_id=v_target and is_active)
      then raise exception 'attendance_review_denied' using errcode='42501'; end if;
    if exists(select 1 from public.attendance_effective_sessions(p_workspace_id,v_target) s
      where (s.session_id is distinct from v_request.session_id
        or (s.session_id is null and s.work_date<>v_request.work_date))
        and s.checked_in < v_request.proposed_out and coalesce(s.checked_out,'infinity'::timestamptz)>v_request.proposed_in)
      then raise exception 'correction_overlaps_session'; end if;
    if v_request.session_id is not null then
      select * into v_session from public.attendance_sessions where id=v_request.session_id for update;
      if v_session.checked_out_at is null then
        v_zone := public.attendance_timezone((select time_zone from public.attendance_worksites where id=v_session.worksite_id));
        if (public.attendance_day_record(p_workspace_id,v_target,v_session.work_date,v_now,v_zone)
          ->>'missed_checkout')::boolean is not true then raise exception 'active_workday_cannot_be_corrected'; end if;
        update public.attendance_breaks set ended_at=v_now where session_id=v_session.id and ended_at is null;
        update public.attendance_sessions set checked_out_at=v_now,break_started_at=null where id=v_session.id;
      end if;
    end if;
  end if;
  update public.attendance_corrections set status=case when p_approve then 'approved' else 'rejected' end,
    decided_at=v_now,reviewer_id=v_reviewer,decision_note=nullif(trim(p_note),'')
    where id=p_correction_id returning * into v_request;
  return to_jsonb(v_request);
end;
$$;

revoke all on function public.attendance_timezone(text), public.set_attendance_work_date(),
  public.attendance_effective_sessions(uuid,text),public.attendance_day_record(uuid,text,date,timestamptz,text)
  from public, anon, authenticated;
revoke all on function public.attendance_dashboard(uuid),public.attendance_month(uuid,date),
  public.mutate_attendance_workday(uuid,uuid,uuid,text,text,uuid,text),
  public.submit_attendance_correction(uuid,uuid,date,uuid,text,time,time,boolean,text,text),
  public.pending_attendance_corrections(uuid),public.decide_attendance_correction(uuid,uuid,boolean,text)
  from public, anon, authenticated;
grant execute on function public.attendance_dashboard(uuid),public.attendance_month(uuid,date),
  public.mutate_attendance_workday(uuid,uuid,uuid,text,text,uuid,text),
  public.submit_attendance_correction(uuid,uuid,date,uuid,text,time,time,boolean,text,text),
  public.pending_attendance_corrections(uuid),public.decide_attendance_correction(uuid,uuid,boolean,text)
  to authenticated;

commit;
