begin;

create table public.leave_types (
  workspace_id uuid not null references public.workspaces(id),
  code text not null,
  label text not null,
  requires_balance boolean not null default true,
  requires_attachment boolean not null default false,
  allows_half_day boolean not null default true,
  primary key (workspace_id,code)
);
create table public.leave_entitlements (
  workspace_id uuid not null,
  clerk_user_id text not null,
  code text not null,
  year int not null check (year between 1900 and 2200),
  half_units int not null check (half_units>=0),
  primary key (workspace_id,clerk_user_id,code,year),
  foreign key (workspace_id,clerk_user_id) references public.workspace_memberships(workspace_id,clerk_user_id),
  foreign key (workspace_id,code) references public.leave_types(workspace_id,code)
);
create table public.expense_policies (
  workspace_id uuid primary key references public.workspaces(id),
  currency text not null default 'INR' check (currency ~ '^[A-Z]{3}$'),
  requires_receipt boolean not null default true
);
create table public.mileage_rates (
  workspace_id uuid not null references public.workspaces(id),
  vehicle text not null check (vehicle in ('two_wheeler','car')),
  effective_from date not null,
  minor_per_km int not null check (minor_per_km between 1 and 1000000),
  primary key(workspace_id,vehicle,effective_from)
);
create table public.employee_requests (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  clerk_user_id text not null,
  kind text not null check (kind in ('leave','receipt','mileage')),
  status text not null default 'pending' check (status in ('pending','approved','rejected','withdrawn','reimbursed')),
  category text not null,
  starts_on date not null,
  ends_on date not null,
  half_period text check (half_period in ('first','second')),
  half_units int,
  description text not null,
  attachment text,
  merchant text,
  currency text,
  amount_minor bigint,
  distance_m int,
  rate_minor int,
  submitted_at timestamptz not null default clock_timestamp(),
  foreign key(workspace_id,clerk_user_id) references public.workspace_memberships(workspace_id,clerk_user_id)
);
create index employee_requests_lookup on public.employee_requests(workspace_id,clerk_user_id,kind,starts_on);
create unique index employee_mileage_once on public.employee_requests(workspace_id,clerk_user_id,starts_on)
  where kind='mileage' and status in ('pending','approved','reimbursed');
create table public.employee_request_days (
  request_id uuid not null references public.employee_requests(id),
  day date not null,
  half_units int not null check (half_units in (1,2)),
  primary key(request_id,day)
);
create table public.employee_request_events (
  id bigint generated always as identity primary key,
  request_id uuid not null references public.employee_requests(id),
  actor text not null,
  status text not null,
  note text,
  event_at timestamptz not null default clock_timestamp(),
  operation uuid unique,
  snapshot jsonb not null
);
alter table public.attendance_leave_records add column half_period text check (half_period in ('first','second'));
alter table public.attendance_leave_records add column employee_request_id uuid references public.employee_requests(id);

alter table public.leave_types enable row level security;
alter table public.leave_entitlements enable row level security;
alter table public.expense_policies enable row level security;
alter table public.mileage_rates enable row level security;
alter table public.employee_requests enable row level security;
alter table public.employee_request_days enable row level security;
alter table public.employee_request_events enable row level security;
revoke all on public.leave_types,public.leave_entitlements,public.expense_policies,public.mileage_rates,
  public.employee_requests,public.employee_request_days,public.employee_request_events from public,anon,authenticated;
grant select,insert,update,delete on public.leave_types,public.leave_entitlements,public.expense_policies,public.mileage_rates to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
  ('employee-request-files','employee-request-files',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf']);

create function public.request_file_access(p_path text,p_write boolean) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare
  w uuid;
  u text;
begin
  if p_path !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/user_[A-Za-z0-9_-]+/[0-9a-f-]{36}\.(jpg|png|webp|pdf)$' then return false; end if;
  w := split_part(p_path,'/',1)::uuid;
  u := public.verified_workspace_member(w);
  if u is null then return false; end if;
  if p_write then return u=split_part(p_path,'/',2); end if;
  return exists(select 1 from public.employee_request_events e join public.employee_requests r on r.id=e.request_id
    where r.workspace_id=w and e.snapshot->>'attachment'=p_path and
    (u=r.clerk_user_id or exists(select 1 from public.attendance_reviewers a where a.workspace_id=w and a.clerk_user_id=u)));
end $$;
revoke all on function public.request_file_access(text,boolean) from public,anon,authenticated;
grant execute on function public.request_file_access(text,boolean) to authenticated;
create policy "Upload employee request evidence" on storage.objects for insert to authenticated
  with check(bucket_id='employee-request-files' and public.request_file_access(name,true));
create policy "Read authorised request evidence" on storage.objects for select to authenticated
  using(bucket_id='employee-request-files' and public.request_file_access(name,false));

create function public.request_workdays(w uuid,a date,b date) returns setof date
language sql stable set search_path='' as $$
  select g.d::date from generate_series(a::timestamp,b::timestamp,interval '1 day') g(d)
  join lateral (select s.weekdays from public.attendance_shifts s where s.workspace_id=w
    and s.effective_from<=g.d::date order by s.effective_from desc limit 1) s on true
  where extract(isodow from g.d)::smallint=any(s.weekdays)
    and not exists(select 1 from public.attendance_holidays h where h.workspace_id=w and h.holiday_on=g.d::date)
$$;
create function public.request_balance(w uuid,u text,c text,y int) returns jsonb
language sql stable set search_path='' as $$
  select jsonb_build_object('allocated',coalesce((select half_units from public.leave_entitlements
    where workspace_id=w and clerk_user_id=u and code=c and year=y),0),
    'used',coalesce(sum(d.half_units) filter(where r.status='approved'),0),
    'pending',coalesce(sum(d.half_units) filter(where r.status='pending'),0))
  from public.employee_request_days d join public.employee_requests r on r.id=d.request_id
  where r.workspace_id=w and r.clerk_user_id=u and r.kind='leave' and r.category=c and extract(year from d.day)=y
$$;
create function public.request_payload(p_id uuid) returns jsonb
language sql stable set search_path='' as $$
 select to_jsonb(r)||jsonb_build_object('label',coalesce(t.label,r.category),
  'events',coalesce((select jsonb_agg(jsonb_build_object('status',e.status,'note',e.note,'at',e.event_at,
    'actor',case when e.actor=r.clerk_user_id then 'You' else 'Reviewer' end) order by e.id)
    from public.employee_request_events e where e.request_id=r.id),'[]'::jsonb))
 from public.employee_requests r left join public.leave_types t on t.workspace_id=r.workspace_id and t.code=r.category and r.kind='leave'
 where r.id=p_id
$$;
create function public.employee_requests_overview(p_workspace_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
 u text := public.verified_workspace_member(p_workspace_id);
 d date := timezone(public.customer_workspace_zone(p_workspace_id),statement_timestamp())::date;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 return jsonb_build_object('today',d,
 'currency',coalesce((select currency from public.expense_policies where workspace_id=p_workspace_id),'INR'),
 'requires_receipt',coalesce((select requires_receipt from public.expense_policies where workspace_id=p_workspace_id),true),
 'types',(select coalesce(jsonb_agg(to_jsonb(t)||public.request_balance(p_workspace_id,u,t.code,extract(year from d)::int) order by t.label),'[]')
   from public.leave_types t where t.workspace_id=p_workspace_id),
 'requests',(select coalesce(jsonb_agg(public.request_payload(r.id) order by r.submitted_at desc,r.id),'[]')
   from public.employee_requests r where r.workspace_id=p_workspace_id and r.clerk_user_id=u));
end $$;
create function public.employee_leave_quote(p_workspace_id uuid,p_code text,p_start date,p_end date,p_half text default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 u text := public.verified_workspace_member(p_workspace_id);
 t public.leave_types;
 n int;
 b jsonb;
 enough boolean;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 select * into t from public.leave_types where workspace_id=p_workspace_id and code=p_code;
 if not found then raise exception 'leave_type_unavailable'; end if;
 if p_start is null or p_end is null or not isfinite(p_start) or not isfinite(p_end)
   or p_end<p_start or p_end-p_start>365
   or (p_half is not null and (p_half not in ('first','second') or p_end<>p_start or not t.allows_half_day))
 then raise exception 'invalid_leave_dates'; end if;
 with days_by_year as (
   select extract(year from d.day)::int as year, count(*)*(case when p_half is null then 2 else 1 end) as units
   from public.request_workdays(p_workspace_id,p_start,p_end) d(day) group by 1
 ), balances as (
   select y.units, public.request_balance(p_workspace_id,u,p_code,y.year) as balance from days_by_year y
 )
 select coalesce(sum(units),0),jsonb_build_object(
   'allocated',coalesce(sum((balance->>'allocated')::int),0),
   'used',coalesce(sum((balance->>'used')::int),0),
   'pending',coalesce(sum((balance->>'pending')::int),0)),
   coalesce(bool_and((balance->>'allocated')::int-(balance->>'used')::int-(balance->>'pending')::int>=units),true)
 into n,b,enough from balances;
 return b||jsonb_build_object('half_units',n,'sufficient',not t.requires_balance or enough);
end $$;
create function public.employee_mileage_quote(p_workspace_id uuid,p_date date,p_vehicle text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 u text := public.verified_workspace_member(p_workspace_id);
 r int;
 m int;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 select minor_per_km into r from public.mileage_rates where workspace_id=p_workspace_id
   and vehicle=p_vehicle and effective_from<=p_date order by effective_from desc limit 1;
 if r is null then raise exception 'mileage_rate_unavailable'; end if;
 select coalesce(round(sum(e.metres)),0)::int into m
 from public.attendance_journey_edges(p_workspace_id,u,p_date) e
 join public.attendance_sessions s on s.id=(e.point).session_id
 where s.checked_out_at is not null and (e.point).recorded_at<s.checked_out_at;
 return jsonb_build_object('rate_minor',r,'distance_m',m,'amount_minor',round(m::numeric*r/1000)::bigint);
end $$;

create function public.submit_employee_request(p_workspace_id uuid,p_operation uuid,p_fields jsonb,p_existing uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u text := public.verified_workspace_member(p_workspace_id);
 k text := p_fields->>'kind';
 c text := p_fields->>'category';
 a date := (p_fields->>'starts_on')::date;
 b date := coalesce((p_fields->>'ends_on')::date,a);
 h text := p_fields->>'half_period';
 n text := trim(coalesce(p_fields->>'description',''));
 ext text := p_fields->>'extension';
 f text;
 q jsonb;
 t public.leave_types;
 r public.employee_requests;
 policy public.expense_policies;
 today date := timezone(public.customer_workspace_zone(p_workspace_id),statement_timestamp())::date;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 if p_operation is null then raise exception 'request_operation_required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(u,0));
 select x.* into r from public.employee_request_events e join public.employee_requests x on x.id=e.request_id
   where e.operation=p_operation and x.workspace_id=p_workspace_id and x.clerk_user_id=u;
 if found then return public.request_payload(r.id); end if;
 if p_existing is not null then
   select * into r from public.employee_requests where id=p_existing and workspace_id=p_workspace_id and clerk_user_id=u;
   if not found or r.status<>'rejected' or r.kind='leave' or r.kind is distinct from k then raise exception 'request_not_editable'; end if;
   f:=r.attachment;
 end if;
 if a is null or not isfinite(a) or length(n) not between 3 and 2000 then raise exception 'request_fields_required'; end if;
 if ext is not null then
   if ext not in ('jpg','png','webp','pdf') then raise exception 'invalid_attachment'; end if;
   f:=p_workspace_id::text||'/'||u||'/'||p_operation::text||'.'||ext;
   if not exists(select 1 from storage.objects where bucket_id='employee-request-files' and name=f) then raise exception 'attachment_required'; end if;
 end if;
 select * into policy from public.expense_policies where workspace_id=p_workspace_id;
 if k='leave' then
   q:=public.employee_leave_quote(p_workspace_id,c,a,b,h);
   select * into t from public.leave_types where workspace_id=p_workspace_id and code=c;
   if (q->>'half_units')::int=0 then raise exception 'no_working_days'; end if;
   if not (q->>'sufficient')::boolean then raise exception 'insufficient_leave_balance'; end if;
   if t.requires_attachment and f is null then raise exception 'attachment_required'; end if;
   if exists(select 1 from public.request_workdays(p_workspace_id,a,b) as d(day)
    where exists(select 1 from public.employee_request_days x join public.employee_requests y on y.id=x.request_id
      where y.workspace_id=p_workspace_id and y.clerk_user_id=u and y.status in ('pending','approved') and x.day=d.day)
    or exists(select 1 from public.attendance_leave_records l where l.workspace_id=p_workspace_id and l.clerk_user_id=u
      and l.status='approved' and d.day between l.starts_on and l.ends_on)) then raise exception 'leave_overlap'; end if;
 elsif k='receipt' then
   if a>today or c is null or c not in ('travel','food','lodging','fuel','parking','phone','gifts','supplies','other')
      or coalesce((p_fields->>'amount_minor')::bigint,0) not between 1 and 1000000000
      or length(trim(coalesce(p_fields->>'merchant',''))) not between 1 and 160 then raise exception 'expense_fields_invalid'; end if;
   if coalesce(policy.requires_receipt,true) and f is null then raise exception 'attachment_required'; end if;
   q:=jsonb_build_object('amount_minor',p_fields->>'amount_minor');
 elsif k='mileage' then
   if a>today then raise exception 'expense_fields_invalid'; end if;
   q:=public.employee_mileage_quote(p_workspace_id,a,c);
   if (q->>'amount_minor')::bigint<=0 then raise exception 'no_eligible_mileage'; end if;
   if exists(select 1 from public.employee_requests x where x.workspace_id=p_workspace_id and x.clerk_user_id=u
      and x.kind='mileage' and x.starts_on=a and x.status in ('pending','approved','reimbursed'))
   then raise exception 'mileage_already_claimed'; end if;
 else raise exception 'invalid_request_kind';
 end if;
 insert into public.employee_requests(id,workspace_id,clerk_user_id,kind,category,starts_on,ends_on,half_period,half_units,
   description,attachment,merchant,currency,amount_minor,distance_m,rate_minor)
 values(coalesce(p_existing,gen_random_uuid()),p_workspace_id,u,k,c,a,case when k='leave' then b else a end,
   case when k='leave' then h end,(q->>'half_units')::int,n,f,
   case when k='receipt' then trim(p_fields->>'merchant') end,
   case when k<>'leave' then coalesce(r.currency,policy.currency,'INR') end,
   (q->>'amount_minor')::bigint,(q->>'distance_m')::int,(q->>'rate_minor')::int)
 on conflict(id) do update set status='pending',category=excluded.category,starts_on=excluded.starts_on,ends_on=excluded.ends_on,
   description=excluded.description,attachment=excluded.attachment,merchant=excluded.merchant,currency=excluded.currency,
   amount_minor=excluded.amount_minor,distance_m=excluded.distance_m,rate_minor=excluded.rate_minor,submitted_at=clock_timestamp()
 returning * into r;
 if k='leave' then
   insert into public.employee_request_days select r.id,d,case when h is null then 2 else 1 end
    from public.request_workdays(p_workspace_id,a,b) d;
 end if;
 insert into public.employee_request_events(request_id,actor,status,operation,snapshot)
   values(r.id,u,case when p_existing is null then 'submitted' else 'resubmitted' end,p_operation,to_jsonb(r));
 return public.request_payload(r.id);
end $$;

create function public.change_employee_request(p_workspace_id uuid,p_id uuid,p_status text,p_note text default null,
 p_expected_submission timestamptz default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u text := public.verified_workspace_member(p_workspace_id);
 r public.employee_requests;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 select * into r from public.employee_requests where workspace_id=p_workspace_id and id=p_id;
 if not found or not coalesce((p_status='withdrawn' and r.clerk_user_id=u and r.kind='leave') or
   (p_status in ('approved','rejected','reimbursed') and r.clerk_user_id<>u and exists
     (select 1 from public.attendance_reviewers where workspace_id=p_workspace_id and clerk_user_id=u)),false)
 then raise exception 'request_review_denied' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended(r.clerk_user_id,0));
 select * into r from public.employee_requests where id=p_id for update;
 if p_status<>'withdrawn' and r.submitted_at is distinct from p_expected_submission
 then raise exception 'request_status_conflict'; end if;
 if r.status=p_status then return public.request_payload(r.id); end if;
 if not ((r.status='pending' and p_status in ('withdrawn','approved','rejected')) or
   (r.status='approved' and r.kind<>'leave' and p_status='reimbursed')) then raise exception 'request_status_conflict'; end if;
 if length(coalesce(p_note,''))>1000 or (p_status='rejected' and length(trim(coalesce(p_note,'')))<3)
 then raise exception 'decision_note_required'; end if;
 if r.kind='leave' and p_status='approved' then
   if exists(select 1 from public.employee_request_days d join public.attendance_leave_records l
     on l.workspace_id=r.workspace_id and l.clerk_user_id=r.clerk_user_id and l.status='approved'
     and d.day between l.starts_on and l.ends_on where d.request_id=r.id)
   then raise exception 'leave_overlap'; end if;
   insert into public.attendance_leave_records(workspace_id,clerk_user_id,title,starts_on,ends_on,status,half_period,employee_request_id)
     select r.workspace_id,r.clerk_user_id,t.label,d.day,d.day,'approved',r.half_period,r.id
     from public.employee_request_days d join public.leave_types t on t.workspace_id=r.workspace_id and t.code=r.category
     where d.request_id=r.id;
 end if;
 update public.employee_requests set status=p_status where id=r.id returning * into r;
 insert into public.employee_request_events(request_id,actor,status,note,snapshot)
   values(r.id,u,p_status,nullif(trim(p_note),''),to_jsonb(r));
 return public.request_payload(r.id);
end $$;
create function public.pending_employee_requests(p_workspace_id uuid) returns setof jsonb
language plpgsql stable security definer set search_path='' as $$
declare u text := public.verified_workspace_member(p_workspace_id);
begin
 if not exists(select 1 from public.attendance_reviewers where workspace_id=p_workspace_id and clerk_user_id=u)
 then raise exception 'request_review_denied' using errcode='42501'; end if;
 return query select public.request_payload(id) from public.employee_requests
   where workspace_id=p_workspace_id and clerk_user_id<>u and status='pending' order by submitted_at;
end $$;

alter function public.attendance_day_record(uuid,text,date,timestamptz,text) rename to attendance_day_record_before_requests;
create function public.attendance_day_record(p_workspace uuid,p_user text,p_date date,p_now timestamptz,p_zone text)
returns jsonb language sql stable set search_path='' as $$
 select public.attendance_day_record_before_requests(p_workspace,p_user,p_date,p_now,p_zone)||
   jsonb_build_object('leave_half',(select half_period from public.attendance_leave_records
   where workspace_id=p_workspace and clerk_user_id=p_user and status='approved' and p_date between starts_on and ends_on
   order by starts_on desc,id limit 1))
$$;
revoke all on function public.request_workdays(uuid,date,date),public.request_balance(uuid,text,text,int),
 public.request_payload(uuid),public.attendance_day_record(uuid,text,date,timestamptz,text)
 from public,anon,authenticated;
revoke all on function public.employee_requests_overview(uuid),public.employee_leave_quote(uuid,text,date,date,text),
 public.employee_mileage_quote(uuid,date,text),public.submit_employee_request(uuid,uuid,jsonb,uuid),
 public.change_employee_request(uuid,uuid,text,text,timestamptz),public.pending_employee_requests(uuid) from public,anon,authenticated;
grant execute on function public.employee_requests_overview(uuid),public.employee_leave_quote(uuid,text,date,date,text),
 public.employee_mileage_quote(uuid,date,text),public.submit_employee_request(uuid,uuid,jsonb,uuid),
 public.change_employee_request(uuid,uuid,text,text,timestamptz),public.pending_employee_requests(uuid) to authenticated;
commit;
