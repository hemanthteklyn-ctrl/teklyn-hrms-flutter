begin;

create table public.customers (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id),
  created_by text not null,
  request_id uuid not null,
  name text not null check (length(trim(name)) between 2 and 120),
  contact_name text check (length(contact_name)<=120),
  phone text not null check (phone ~ '^\+?[0-9]{8,15}$'),
  email text check (length(email)<=254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
  category text not null check (category in ('retail','wholesale','industrial','distributor')),
  address text not null check (length(trim(address)) between 3 and 250),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  notes text check (length(notes)<=1000),
  is_active boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  unique (workspace_id,id),
  unique (workspace_id,created_by,request_id),
  foreign key (workspace_id,created_by)
    references public.workspace_memberships(workspace_id,clerk_user_id)
);

create index customers_workspace_name on public.customers(workspace_id,lower(name),id);

create table public.customer_visit_policies (
  workspace_id uuid primary key references public.workspaces(id),
  radius_m integer not null default 200 check (radius_m between 25 and 5000),
  max_accuracy_m integer not null default 50 check (max_accuracy_m between 5 and 200)
);

alter table public.attendance_plan_items add column customer_id uuid;
alter table public.attendance_plan_items add constraint attendance_plan_customer_fk
  foreign key (workspace_id,customer_id) references public.customers(workspace_id,id);

alter table public.attendance_sessions add constraint attendance_session_employee_scope
  unique (workspace_id,clerk_user_id,id);
alter table public.attendance_plan_items add constraint attendance_plan_employee_scope
  unique (workspace_id,clerk_user_id,id);

create table public.customer_visits (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  clerk_user_id text not null,
  session_id uuid not null,
  customer_id uuid not null,
  plan_id uuid unique,
  request_id uuid not null,
  work_date date not null,
  started_at timestamptz not null,
  completed_at timestamptz,
  purpose text not null check (purpose in ('order_follow_up','new_order','collection','relationship','other')),
  outcome text check (outcome in ('order_placed','follow_up','not_interested','payment_collected')),
  notes text check (length(notes)<=2000),
  exception_reason text check (length(trim(exception_reason)) between 3 and 500),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision not null check (accuracy_m between 0 and 200),
  distance_m double precision not null check (distance_m>=0),
  radius_m integer not null,
  fix_at timestamptz not null,
  check ((completed_at is null and outcome is null) or
    (completed_at is not null and completed_at>=started_at and outcome is not null)),
  unique (workspace_id,clerk_user_id,request_id),
  foreign key (workspace_id,customer_id) references public.customers(workspace_id,id),
  foreign key (workspace_id,clerk_user_id,session_id)
    references public.attendance_sessions(workspace_id,clerk_user_id,id),
  foreign key (workspace_id,clerk_user_id,plan_id)
    references public.attendance_plan_items(workspace_id,clerk_user_id,id)
);

create unique index one_open_customer_visit on public.customer_visits(clerk_user_id) where completed_at is null;
create index customer_visit_history on public.customer_visits(workspace_id,clerk_user_id,work_date desc,started_at desc);
create index customer_visit_recency on public.customer_visits(workspace_id,clerk_user_id,customer_id,completed_at desc);

create table public.customer_visit_photos (
  id uuid primary key,
  visit_id uuid not null references public.customer_visits(id),
  file_path text not null unique,
  captured_at timestamptz not null,
  fix_at timestamptz not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision not null check (accuracy_m between 0 and 200),
  caption text check (length(caption)<=200),
  created_at timestamptz not null default clock_timestamp()
);

alter table public.customers enable row level security;
alter table public.customer_visit_policies enable row level security;
alter table public.customer_visits enable row level security;
alter table public.customer_visit_photos enable row level security;

revoke all on public.customers,public.customer_visit_policies,public.customer_visits,public.customer_visit_photos
  from public, anon, authenticated;
grant select,insert,update on public.customers,public.customer_visit_policies to service_role;
grant select on public.customer_visits,public.customer_visit_photos to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
  values ('customer-visit-photos','customer-visit-photos',false,5242880,array['image/jpeg']);

create function public.customer_visit_photo_access(p_name text,p_write boolean)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.customer_visit_photos p
    join public.customer_visits v on v.id=p.visit_id
    where p.file_path=p_name and v.clerk_user_id=public.verified_workspace_member(v.workspace_id)
      and (not p_write or v.completed_at is null)
  )
$$;
revoke all on function public.customer_visit_photo_access(text,boolean) from public, anon, authenticated;
grant execute on function public.customer_visit_photo_access(text,boolean) to authenticated;

create policy "Employee can upload a reserved visit photo" on storage.objects for insert to authenticated
  with check (bucket_id='customer-visit-photos' and public.customer_visit_photo_access(name,true));
create policy "Employee can read their visit photo" on storage.objects for select to authenticated
  using (bucket_id='customer-visit-photos' and public.customer_visit_photo_access(name,false));

create function public.customer_workspace_zone(p_workspace_id uuid) returns text
language sql stable set search_path = ''
as $$
  select public.attendance_timezone((select time_zone from public.attendance_worksites
    where workspace_id=p_workspace_id and is_active))
$$;

create function public.customer_distance_m(a_lat double precision,a_lng double precision,
  b_lat double precision,b_lng double precision) returns double precision
language sql immutable strict set search_path = ''
as $$
  select 12742000 * asin(sqrt(least(1::double precision,
    power(sin(radians(a_lat-b_lat)/2),2)+cos(radians(a_lat))*cos(radians(b_lat))*
    power(sin(radians(a_lng-b_lng)/2),2))))
$$;

create function public.customer_catalog(p_workspace_id uuid,p_query text default '',p_category text default null,
  p_visit_state text default null,p_sort text default 'name',p_lat double precision default null,
  p_lng double precision default null,p_max_distance double precision default null,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_zone text := public.customer_workspace_zone(p_workspace_id);
  v_today date := timezone(v_zone,statement_timestamp())::date;
  v_tomorrow timestamptz := (v_today+1)::timestamp at time zone v_zone;
  v_week_start timestamptz := date_trunc('week',v_today::timestamp) at time zone v_zone;
  v_result jsonb;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  if p_offset is null or p_offset<0 or p_sort not in ('name','nearest','due','recent')
    or length(p_query)>160 then raise exception 'invalid_customer_filter'; end if;
  if p_max_distance is not null and (p_max_distance not between 1 and 100000
      or p_lat is null or p_lng is null) then raise exception 'customer_location_required'; end if;
  if p_lat is not null and p_lat not between -90 and 90
    or p_lng is not null and p_lng not between -180 and 180 then raise exception 'invalid_customer_location'; end if;
  with rows as (
    select c.*,
      public.customer_distance_m(c.latitude,c.longitude,p_lat,p_lng) as distance_m,
      (select max(v.completed_at) from public.customer_visits v where v.workspace_id=p_workspace_id
        and v.clerk_user_id=v_user and v.customer_id=c.id) as last_visited_at,
      exists (select 1 from public.attendance_plan_items p where p.workspace_id=p_workspace_id
        and p.clerk_user_id=v_user and p.customer_id=c.id and p.completed_at is null
        and p.starts_at<v_tomorrow) as due
    from public.customers c where c.workspace_id=p_workspace_id and c.is_active
      and (p_category is null or c.category=p_category)
      and (coalesce(trim(p_query),'')='' or strpos(lower(concat_ws(' ',c.name,c.contact_name,c.address,c.phone)),
        lower(trim(p_query)))>0)
  ), page as (
    select * from rows where (p_max_distance is null or distance_m<=p_max_distance)
      and (p_visit_state is null or case p_visit_state
        when 'due' then due
        when 'never' then last_visited_at is null
        when 'recent' then last_visited_at>=v_week_start
        when 'older' then last_visited_at<v_week_start
        else false end)
    order by case when p_sort='nearest' then distance_m end nulls last,
      case when p_sort='due' then due end desc,
      case when p_sort='recent' then last_visited_at end desc nulls last,lower(name),id
    offset p_offset limit 41
  )
  select coalesce(jsonb_agg(to_jsonb(page)-array['workspace_id','created_by','request_id']),'[]'::jsonb)
    into v_result from page;
  return jsonb_build_object('items',v_result - 40,'has_more',jsonb_array_length(v_result)>40);
end;
$$;

create function public.create_customer(p_workspace_id uuid,p_request_id uuid,p_customer jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_row public.customers;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_row from public.customers where workspace_id=p_workspace_id and created_by=v_user and request_id=p_request_id;
  if found then return to_jsonb(v_row); end if;
  insert into public.customers(workspace_id,created_by,request_id,name,contact_name,phone,email,category,address,latitude,longitude,notes)
  values(p_workspace_id,v_user,p_request_id,trim(p_customer->>'name'),nullif(trim(p_customer->>'contact_name'),''),
    trim(p_customer->>'phone'),nullif(trim(p_customer->>'email'),''),p_customer->>'category',trim(p_customer->>'address'),
    (p_customer->>'latitude')::double precision,(p_customer->>'longitude')::double precision,nullif(trim(p_customer->>'notes'),''))
  returning * into v_row;
  return to_jsonb(v_row);
end;
$$;

create function public.customer_visit_payload(p_visit_id uuid,p_photos boolean default false)
returns jsonb language sql stable set search_path = ''
as $$
  select to_jsonb(v)||jsonb_build_object('customer_name',c.name,'customer_address',c.address,
    'customer_category',c.category,'customer_phone',c.phone,'customer_latitude',c.latitude,'customer_longitude',c.longitude,
    'utc_offset_seconds',extract(epoch from timezone(public.customer_workspace_zone(v.workspace_id),v.started_at)
      -timezone('UTC',v.started_at))::integer,
    'photos',case when p_photos then coalesce((select jsonb_agg(to_jsonb(p) order by p.captured_at,p.id)
      from public.customer_visit_photos p where p.visit_id=v.id and exists (select 1 from storage.objects o
        where o.bucket_id='customer-visit-photos' and o.name=p.file_path)),'[]'::jsonb) else '[]'::jsonb end)
  from public.customer_visits v join public.customers c on c.workspace_id=v.workspace_id and c.id=v.customer_id
  where v.id=p_visit_id
$$;

create function public.customer_detail(p_workspace_id uuid,p_customer_id uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_result jsonb;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  select (to_jsonb(c)-array['workspace_id','created_by','request_id'])||
    jsonb_build_object('visits',coalesce((select jsonb_agg(public.customer_visit_payload(v.id)
      order by v.started_at desc) from (
        select id,started_at from public.customer_visits
        where workspace_id=p_workspace_id and clerk_user_id=v_user and customer_id=p_customer_id
        order by started_at desc,id limit 5) v),'[]'::jsonb))
    into v_result from public.customers c where c.workspace_id=p_workspace_id and c.id=p_customer_id;
  if v_result is null then raise exception 'customer_unavailable' using errcode='42501'; end if;
  return v_result;
end;
$$;

create function public.customer_visit_check(p_workspace_id uuid,p_customer_id uuid,p_fix jsonb)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_customer public.customers;
  v_policy public.customer_visit_policies;
  v_now timestamptz := statement_timestamp();
  v_fix_at timestamptz := (p_fix->>'captured_at')::timestamptz;
  v_lat double precision := (p_fix->>'latitude')::double precision;
  v_lng double precision := (p_fix->>'longitude')::double precision;
  v_accuracy double precision := (p_fix->>'accuracy_m')::double precision;
  v_session uuid;
  v_break timestamptz;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  select * into v_customer from public.customers where workspace_id=p_workspace_id and id=p_customer_id and is_active;
  if not found then raise exception 'customer_unavailable' using errcode='42501'; end if;
  select * into v_policy from public.customer_visit_policies where workspace_id=p_workspace_id;
  select id,break_started_at into v_session,v_break from public.attendance_sessions
    where workspace_id=p_workspace_id and clerk_user_id=v_user and checked_out_at is null;
  if v_session is null then raise exception 'visit_check_in_required'; end if;
  if v_break is not null then raise exception 'visit_end_break_required'; end if;
  if not coalesce(v_fix_at between v_now-interval '2 minutes' and v_now+interval '10 seconds'
    and v_lat between -90 and 90 and v_lng between -180 and 180 and
    v_accuracy between 0 and coalesce(v_policy.max_accuracy_m,50),false)
  then raise exception 'visit_location_uncertain'; end if;
  return jsonb_build_object('session_id',v_session,'radius_m',coalesce(v_policy.radius_m,200),
    'distance_m',public.customer_distance_m(v_lat,v_lng,v_customer.latitude,v_customer.longitude),
    'accuracy_m',v_accuracy);
end;
$$;

create function public.start_customer_visit(p_workspace_id uuid,p_customer_id uuid,p_request_id uuid,
  p_purpose text,p_fix jsonb,p_reason text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_visit public.customer_visits;
  v_check jsonb;
  v_session uuid;
  v_work_date date;
  v_plan uuid;
  v_zone text := public.customer_workspace_zone(p_workspace_id);
  v_reason text;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_visit from public.customer_visits
    where workspace_id=p_workspace_id and clerk_user_id=v_user and request_id=p_request_id;
  if found then
    if v_visit.customer_id<>p_customer_id then raise exception 'visit_request_conflict'; end if;
    return public.customer_visit_payload(v_visit.id,true);
  end if;
  select * into v_visit from public.customer_visits where clerk_user_id=v_user and completed_at is null;
  if found then
    raise exception 'visit_already_active';
  end if;
  v_check := public.customer_visit_check(p_workspace_id,p_customer_id,p_fix);
  if (v_check->>'distance_m')::double precision>(v_check->>'radius_m')::integer then
    if coalesce(length(trim(p_reason)),0)<3 then raise exception 'visit_reason_required'; end if;
    v_reason := trim(p_reason);
  end if;
  v_session := (v_check->>'session_id')::uuid;
  select work_date into v_work_date from public.attendance_sessions where id=v_session;
  select p.id into v_plan from public.attendance_plan_items p
    where p.workspace_id=p_workspace_id and p.clerk_user_id=v_user and p.customer_id=p_customer_id
      and p.completed_at is null and p.starts_at >= (v_work_date::timestamp at time zone v_zone)
      and p.starts_at < ((v_work_date+1)::timestamp at time zone v_zone)
      and not exists (select 1 from public.customer_visits v where v.plan_id=p.id)
    order by p.starts_at,p.id limit 1;
  insert into public.customer_visits(workspace_id,clerk_user_id,session_id,customer_id,plan_id,request_id,work_date,
    started_at,purpose,exception_reason,latitude,longitude,accuracy_m,distance_m,radius_m,fix_at)
  values(p_workspace_id,v_user,v_session,p_customer_id,v_plan,p_request_id,v_work_date,clock_timestamp(),p_purpose,v_reason,
    (p_fix->>'latitude')::double precision,(p_fix->>'longitude')::double precision,(v_check->>'accuracy_m')::double precision,
    (v_check->>'distance_m')::double precision,(v_check->>'radius_m')::int,(p_fix->>'captured_at')::timestamptz)
  returning * into v_visit;
  return public.customer_visit_payload(v_visit.id,true);
end;
$$;

create function public.reserve_customer_visit_photo(p_workspace_id uuid,p_visit_id uuid,p_photo_id uuid,
  p_captured_at timestamptz,p_fix jsonb,p_caption text default null)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_visit public.customer_visits;
  v_existing public.customer_visit_photos;
  v_fix_at timestamptz := (p_fix->>'captured_at')::timestamptz;
  v_path text := p_workspace_id::text||'/'||p_visit_id::text||'/'||p_photo_id::text||'.jpg';
  v_accuracy integer := coalesce((select max_accuracy_m from public.customer_visit_policies
    where workspace_id=p_workspace_id),50);
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_visit from public.customer_visits where workspace_id=p_workspace_id and clerk_user_id=v_user and id=p_visit_id;
  if not found then raise exception 'visit_unavailable' using errcode='42501'; end if;
  select * into v_existing from public.customer_visit_photos where id=p_photo_id and visit_id=p_visit_id;
  if found then return v_existing.file_path; end if;
  if v_visit.completed_at is not null then raise exception 'visit_closed'; end if;
  if not coalesce(p_captured_at between v_visit.started_at and clock_timestamp()+interval '10 seconds'
    and abs(extract(epoch from v_fix_at-p_captured_at))<=60
    and (p_fix->>'accuracy_m')::double precision between 0 and v_accuracy,false)
  then raise exception 'visit_photo_location_uncertain'; end if;
  delete from public.customer_visit_photos p where p.visit_id=p_visit_id and p.created_at<clock_timestamp()-interval '1 day'
    and not exists(select 1 from storage.objects o where o.bucket_id='customer-visit-photos' and o.name=p.file_path);
  if (select count(*) from public.customer_visit_photos where visit_id=p_visit_id)>=10
    then raise exception 'visit_photo_limit'; end if;
  insert into public.customer_visit_photos(id,visit_id,file_path,captured_at,fix_at,latitude,longitude,accuracy_m,caption)
  values(p_photo_id,p_visit_id,v_path,p_captured_at,v_fix_at,(p_fix->>'latitude')::double precision,
    (p_fix->>'longitude')::double precision,(p_fix->>'accuracy_m')::double precision,nullif(trim(p_caption),''));
  return v_path;
end;
$$;

create function public.complete_customer_visit(p_workspace_id uuid,p_visit_id uuid,p_purpose text,p_outcome text,p_notes text)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_visit public.customer_visits;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user,0));
  select * into v_visit from public.customer_visits where workspace_id=p_workspace_id and clerk_user_id=v_user and id=p_visit_id;
  if not found then raise exception 'visit_unavailable' using errcode='42501'; end if;
  if v_visit.completed_at is not null then return public.customer_visit_payload(v_visit.id,true); end if;
  if p_outcome is null then raise exception 'visit_outcome_required'; end if;
  update public.customer_visits set completed_at=clock_timestamp(),purpose=p_purpose,outcome=p_outcome,notes=nullif(trim(p_notes),'')
    where id=v_visit.id returning * into v_visit;
  update public.attendance_plan_items set completed_at=v_visit.completed_at where id=v_visit.plan_id and completed_at is null;
  return public.customer_visit_payload(v_visit.id,true);
end;
$$;

create function public.customer_visit_detail(p_workspace_id uuid,p_visit_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_id uuid;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  select id into v_id from public.customer_visits where workspace_id=p_workspace_id and clerk_user_id=v_user
    and (id=p_visit_id or (p_visit_id is null and completed_at is null));
  if v_id is null and p_visit_id is not null then raise exception 'visit_unavailable' using errcode='42501'; end if;
  return jsonb_build_object('visit',public.customer_visit_payload(v_id,true));
end;
$$;

create function public.customer_visit_history(p_workspace_id uuid,p_period text default 'today',
  p_customer_id uuid default null,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_today date := timezone(public.customer_workspace_zone(p_workspace_id),statement_timestamp())::date;
  v_start date;
  v_result jsonb;
begin
  if v_user is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
  if p_offset is null or p_offset<0 or p_period is null or p_period not in ('today','week','month','all')
    then raise exception 'invalid_visit_period'; end if;
  v_start := case p_period when 'today' then v_today when 'week' then date_trunc('week',v_today::timestamp)::date
    when 'month' then date_trunc('month',v_today::timestamp)::date else '-infinity'::date end;
  with matches as materialized (
    select id,started_at,completed_at,outcome from public.customer_visits where workspace_id=p_workspace_id
      and clerk_user_id=v_user and work_date between v_start and v_today
      and (p_customer_id is null or customer_id=p_customer_id)
  ), page as (
    select id,started_at from matches order by started_at desc,id offset p_offset limit 41
  )
  select jsonb_build_object('items',(select coalesce(jsonb_agg(public.customer_visit_payload(id)
      order by started_at desc,id),'[]'::jsonb)-40 from page),
    'count',count(*),'has_more',count(*)>p_offset+40,
    'work_seconds',coalesce(sum(extract(epoch from completed_at-started_at))::bigint,0),
    'orders',count(*) filter (where outcome='order_placed'))
  into v_result from matches;
  return v_result;
end;
$$;

create function public.require_customer_visit_finished() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if old.checked_out_at is null and new.checked_out_at is not null and exists (
    select 1 from public.customer_visits where clerk_user_id=new.clerk_user_id
      and session_id=new.id and completed_at is null
  ) then raise exception 'finish_customer_visit_first'; end if;
  return new;
end;
$$;
create trigger attendance_session_finish_customer_visit before update of checked_out_at on public.attendance_sessions
  for each row execute function public.require_customer_visit_finished();

-- Keep planned visits available and replace a matched plan with its actual visit.
alter function public.attendance_journey(uuid,date) rename to attendance_journey_before_customer_visits;
revoke all on function public.attendance_journey_before_customer_visits(uuid,date) from public,anon,authenticated;
create function public.attendance_journey(p_workspace_id uuid,p_work_date date default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  v_journey jsonb := public.attendance_journey_before_customer_visits(p_workspace_id,p_work_date);
  v_user text := public.verified_workspace_member(p_workspace_id);
  v_date date := (v_journey->>'date')::date;
  v_zone text := v_journey->>'time_zone';
  v_items jsonb;
begin
  select coalesce(jsonb_agg(entry order by event_time,entry->>'title'),'[]'::jsonb) into v_items from (
    select v.started_at as event_time,jsonb_build_object('id',v.id,'customer_id',v.customer_id,'title',c.name,
      'address',c.address,'starts_at',v.started_at,'completed_at',v.completed_at,'outcome',v.outcome,
      'local_time',to_char(timezone(v_zone,coalesce(v.completed_at,v.started_at)),'HH24:MI')) as entry
    from public.customer_visits v join public.customers c on c.id=v.customer_id
    where v.workspace_id=p_workspace_id and v.clerk_user_id=v_user and v.work_date=v_date
    union all
    select p.starts_at,jsonb_build_object('customer_id',p.customer_id,'title',p.title,'address',p.address,
      'starts_at',p.starts_at,'completed_at',p.completed_at,
      'local_time',to_char(timezone(v_zone,coalesce(p.completed_at,p.starts_at)),'HH24:MI'))
    from public.attendance_plan_items p where p.workspace_id=p_workspace_id and p.clerk_user_id=v_user
      and p.starts_at >= (v_date::timestamp at time zone v_zone)
      and p.starts_at < ((v_date+1)::timestamp at time zone v_zone)
      and not exists (select 1 from public.customer_visits v where v.plan_id=p.id)
  ) records;
  return jsonb_set(v_journey,'{visits}',v_items);
end;
$$;

revoke all on function public.customer_workspace_zone(uuid),public.customer_distance_m(double precision,double precision,double precision,double precision),
  public.customer_visit_payload(uuid,boolean),public.require_customer_visit_finished() from public,anon,authenticated;
revoke all on function public.customer_catalog(uuid,text,text,text,text,double precision,double precision,double precision,int),
  public.create_customer(uuid,uuid,jsonb),public.customer_detail(uuid,uuid),public.customer_visit_check(uuid,uuid,jsonb),
  public.start_customer_visit(uuid,uuid,uuid,text,jsonb,text),public.reserve_customer_visit_photo(uuid,uuid,uuid,timestamptz,jsonb,text),
  public.complete_customer_visit(uuid,uuid,text,text,text),public.customer_visit_detail(uuid,uuid),
  public.customer_visit_history(uuid,text,uuid,int),public.attendance_journey(uuid,date) from public,anon,authenticated;
grant execute on function public.customer_catalog(uuid,text,text,text,text,double precision,double precision,double precision,int),
  public.create_customer(uuid,uuid,jsonb),public.customer_detail(uuid,uuid),public.customer_visit_check(uuid,uuid,jsonb),
  public.start_customer_visit(uuid,uuid,uuid,text,jsonb,text),public.reserve_customer_visit_photo(uuid,uuid,uuid,timestamptz,jsonb,text),
  public.complete_customer_visit(uuid,uuid,text,text,text),public.customer_visit_detail(uuid,uuid),
  public.customer_visit_history(uuid,text,uuid,int),public.attendance_journey(uuid,date) to authenticated;

commit;
