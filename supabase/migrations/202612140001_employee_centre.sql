begin;

-- Workspace extension of the Clerk-synced profile. Only HR sets employment data.
create table public.employee_details (
 workspace_id uuid, clerk_user_id text,
 employee_number text, job_title text, department text, manager text, joined_on date,
 mobile text, personal_email text, address text, emergency_name text, emergency_phone text,
 avatar text,
 primary key(workspace_id,clerk_user_id),
 foreign key(workspace_id,clerk_user_id) references public.workspace_memberships on delete cascade
);
create table public.workspace_support (
 workspace_id uuid primary key references public.workspaces on delete cascade,
 phone text, chat_url text, email text, hours text
);
create table public.employee_documents (
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null, clerk_user_id text,
 title text not null, object_path text unique not null,
 status text, created_at timestamptz not null default now(),
 foreign key(workspace_id,clerk_user_id) references public.workspace_memberships on delete cascade,
 foreign key(workspace_id) references public.workspaces on delete cascade,
 check(split_part(object_path,'/',1)=workspace_id::text and object_path ~ '^[a-f0-9-]+/[a-zA-Z0-9_-]+\.(pdf|jpg|jpeg|png|webp)$')
);
create table public.employee_notifications (
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null, clerk_user_id text not null,
 category text not null check(category in ('approvals','reminders')),
 title text not null, body text not null,
 target text not null check(target in ('attendance','leave','expense','visit')),
 work_date date, target_id uuid,
 created_at timestamptz not null default clock_timestamp(), read_at timestamptz,
 foreign key(workspace_id,clerk_user_id) references public.workspace_memberships on delete cascade,
 check(case when target='attendance' then work_date is not null and target_id is null
 else target_id is not null and work_date is null end)
);
create index employee_inbox on public.employee_notifications(workspace_id,clerk_user_id,created_at desc);
alter table public.employee_details enable row level security;
alter table public.workspace_support enable row level security;
alter table public.employee_documents enable row level security;
alter table public.employee_notifications enable row level security;
revoke all on public.employee_details,public.workspace_support,public.employee_documents,public.employee_notifications from public,anon,authenticated;
grant select,insert,update,delete on public.employee_details,public.workspace_support,public.employee_documents,public.employee_notifications to service_role;
grant select on public.employee_documents,public.employee_notifications to authenticated;
create policy employee_document_list on public.employee_documents for select to authenticated using (
 public.verified_workspace_member(workspace_id) is not null and
 (clerk_user_id is null or clerk_user_id=public.verified_workspace_member(workspace_id)));
create policy employee_inbox_list on public.employee_notifications for select to authenticated
 using (clerk_user_id=public.verified_workspace_member(workspace_id));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
 ('employee-documents','employee-documents',false,20971520,array['image/jpeg','image/png','image/webp','application/pdf']),
 ('employee-avatars','employee-avatars',false,3145728,array['image/jpeg','image/png','image/webp']);
create policy employee_document_download on storage.objects for select to authenticated
 using(bucket_id='employee-documents' and exists(
 select 1 from public.employee_documents d where d.object_path=objects.name));
create function public.owns_employee_avatar(p_path text) returns boolean language sql stable
 set search_path='' as $$
 select case when p_path ~ '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}/user_[A-Za-z0-9_-]+/[a-f0-9-]{36}\.(jpg|png|webp)$'
 then public.verified_workspace_member(split_part(p_path,'/',1)::uuid)=split_part(p_path,'/',2) else false end
$$;
create policy employee_avatar_upload on storage.objects for insert to authenticated
 with check(bucket_id='employee-avatars' and public.owns_employee_avatar(name));
create policy employee_avatar_download on storage.objects for select to authenticated
 using(bucket_id='employee-avatars' and public.owns_employee_avatar(name));

create function public.save_employee_contact(p_workspace_id uuid,p_contact jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u text:=public.verified_workspace_member(p_workspace_id);
 r public.employee_details;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 if jsonb_typeof(p_contact) is distinct from 'object' or
 p_contact - array['mobile','personal_email','address','emergency_name','emergency_phone','avatar'] <> '{}'::jsonb
 then raise exception 'invalid_contact_fields'; end if;
 r:=jsonb_populate_record(null::public.employee_details,p_contact);
 if r.mobile !~ '^\+?[0-9]{8,15}$' or r.emergency_phone !~ '^\+?[0-9]{8,15}$'
 or (r.emergency_phone is null)<>(nullif(trim(r.emergency_name),'') is null)
 or length(r.address)>500 or length(r.emergency_name)>100 or length(r.personal_email)>254
 or r.personal_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'invalid_contact'; end if;
 if r.avatar is not null and (split_part(r.avatar,'/',1)<>p_workspace_id::text
 or public.owns_employee_avatar(r.avatar) is not true
 or not exists(select from storage.objects where bucket_id='employee-avatars' and name=r.avatar))
 then raise exception 'invalid_photo'; end if;
 insert into public.employee_details(workspace_id,clerk_user_id,mobile,personal_email,address,emergency_name,emergency_phone,avatar)
 values(p_workspace_id,u,r.mobile,r.personal_email,r.address,r.emergency_name,r.emergency_phone,r.avatar)
 on conflict(workspace_id,clerk_user_id) do update set mobile=excluded.mobile, personal_email=excluded.personal_email,
 address=excluded.address,emergency_phone=excluded.emergency_phone, emergency_name=excluded.emergency_name,
 avatar=coalesce(excluded.avatar,employee_details.avatar) returning * into r;
 return to_jsonb(r);
end $$;

create function public.employee_centre(p_workspace_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
 u text:=public.verified_workspace_member(p_workspace_id);
 d date:=timezone(public.customer_workspace_zone(p_workspace_id),statement_timestamp())::date;
begin
 if u is null then raise exception 'workspace_access_denied' using errcode='42501'; end if;
 return jsonb_build_object(
 'details',(select to_jsonb(e) from public.employee_details e where workspace_id=p_workspace_id and clerk_user_id=u),
 'support',(select to_jsonb(s) from public.workspace_support s where workspace_id=p_workspace_id),
 'documents',(select count(*) from public.employee_documents where workspace_id=p_workspace_id and (clerk_user_id=u or clerk_user_id is null)),
 'unread',(select count(*) from public.employee_notifications where workspace_id=p_workspace_id and clerk_user_id=u and read_at is null),
 'visits',(select count(*) from public.customer_visits where workspace_id=p_workspace_id and clerk_user_id=u and completed_at is not null and work_date between date_trunc('month',d)::date and d),
 'leave',(select sum(greatest(0,(b->>'allocated')::int-(b->>'pending')::int-(b->>'used')::int))/2.0
 from public.leave_types t cross join lateral public.request_balance(p_workspace_id,u,t.code,extract(year from d)::int) b
 where t.workspace_id=p_workspace_id and t.requires_balance));
end $$;

create function public.read_employee_notifications(p_workspace_id uuid,p_id uuid default null) returns void
language sql security definer set search_path='' as $$
 update public.employee_notifications set read_at=clock_timestamp()
 where workspace_id=p_workspace_id and clerk_user_id=public.verified_workspace_member(p_workspace_id)
 and read_at is null and (p_id is null or id=p_id)
$$;

create function public.notify_employee_decision() returns trigger language plpgsql security definer set search_path='' as $$
declare dest text; day_key date; ref uuid; message text;
begin
 if tg_table_name='attendance_corrections' then
  dest:='attendance'; day_key:=new.work_date; message:=day_key::text;
 elsif tg_table_name='customer_visits' then
  dest:='visit'; ref:=new.id; message:=replace(new.outcome,'_',' ');
 else
  dest:=case when new.kind='leave' then 'leave' else 'expense' end;
  ref:=new.id; message:=new.category||' · '||new.starts_on;
 end if;
 insert into public.employee_notifications(workspace_id,clerk_user_id,category,target,work_date,target_id,title,body)
 values(new.workspace_id,new.clerk_user_id,case when dest='visit' then 'reminders' else 'approvals' end,
 dest,day_key,ref,initcap(dest)||' '||coalesce(to_jsonb(new)->>'status','completed'),message);
 return new;
end $$;
create trigger notify_request after update of status on public.employee_requests for each row
 when (new.status<>old.status and new.status in ('approved','rejected','reimbursed')) execute function public.notify_employee_decision();
create trigger notify_correction after update of status on public.attendance_corrections for each row
 when(new.status<>old.status) execute function public.notify_employee_decision();
create trigger notify_visit after update of completed_at on public.customer_visits for each row
 when(old.completed_at is null and new.completed_at is not null) execute function public.notify_employee_decision();
revoke all on function public.notify_employee_decision(),public.employee_centre(uuid),public.save_employee_contact(uuid,jsonb),
 public.read_employee_notifications(uuid,uuid),public.owns_employee_avatar(text) from public,anon,authenticated;
grant execute on function public.employee_centre(uuid),public.save_employee_contact(uuid,jsonb),
 public.read_employee_notifications(uuid,uuid),public.owns_employee_avatar(text) to authenticated;
commit;
