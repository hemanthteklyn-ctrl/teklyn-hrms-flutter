-- ============================================================================
-- Phase 2 Migration: employee_profiles Table, RLS Policies, Login RPC,
-- and Private employee-photos Storage Bucket & Policies
-- Target: Supabase PostgreSQL (execute via Supabase Dashboard -> SQL Editor)
-- ============================================================================

-- 1. Gender enum type
do $$
begin
  create type public.gender_type as enum (
    'male',
    'female',
    'other',
    'prefer_not_to_say'
  );
exception
  when duplicate_object then null;
end
$$;

-- 2. Employee Profiles table (never stores passwords or plaintext OTPs)
create table if not exists public.employee_profiles (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid not null unique references auth.users(id) on delete cascade,
  employee_id text not null,
  full_name text not null,
  email text not null,
  mobile_number text not null,
  gender public.gender_type not null,
  address text not null,
  date_of_joining date not null,
  photo_path text,
  email_verified boolean not null default false,
  phone_verified boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint uq_employee_profiles_employee_id unique (employee_id),
  constraint uq_employee_profiles_email unique (email),
  constraint uq_employee_profiles_mobile unique (mobile_number),
  constraint chk_employee_id_not_blank check (char_length(trim(employee_id)) >= 3),
  constraint chk_full_name_not_blank check (char_length(trim(full_name)) >= 2),
  constraint chk_address_not_blank check (char_length(trim(address)) >= 4),
  constraint chk_email_format check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  constraint chk_mobile_e164 check (mobile_number ~ '^\+[1-9][0-9]{7,14}$')
);

-- Case-insensitive unique indexes for employee_id and email
create unique index if not exists uq_employee_profiles_employee_id_ci
  on public.employee_profiles (lower(trim(employee_id)));

create unique index if not exists uq_employee_profiles_email_ci
  on public.employee_profiles (lower(trim(email)));

create index if not exists idx_employee_profiles_auth_user_id
  on public.employee_profiles (auth_user_id);

-- 3. Trigger to normalize fields and protect immutable/admin-managed columns
create or replace function public.handle_employee_profiles_before_write()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.employee_id := trim(new.employee_id);
  new.full_name := trim(new.full_name);
  new.email := lower(trim(new.email));
  new.mobile_number := trim(new.mobile_number);
  new.address := trim(new.address);

  if tg_op = 'UPDATE' then
    new.updated_at := now();
    if current_user = 'authenticated' then
      new.id := old.id;
      new.auth_user_id := old.auth_user_id;
      new.created_at := old.created_at;
      new.is_active := old.is_active;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_employee_profiles_before_write on public.employee_profiles;
create trigger trg_employee_profiles_before_write
  before insert or update on public.employee_profiles
  for each row
  execute function public.handle_employee_profiles_before_write();

-- 4. Row Level Security (RLS) on public.employee_profiles
alter table public.employee_profiles enable row level security;
alter table public.employee_profiles force row level security;

revoke all on table public.employee_profiles from anon, public;
grant select, insert, update on table public.employee_profiles to authenticated;

drop policy if exists "employee_profiles_select_own" on public.employee_profiles;
create policy "employee_profiles_select_own"
  on public.employee_profiles
  for select
  to authenticated
  using (auth_user_id = (select auth.uid()));

drop policy if exists "employee_profiles_insert_own" on public.employee_profiles;
create policy "employee_profiles_insert_own"
  on public.employee_profiles
  for insert
  to authenticated
  with check (auth_user_id = (select auth.uid()));

drop policy if exists "employee_profiles_update_own" on public.employee_profiles;
create policy "employee_profiles_update_own"
  on public.employee_profiles
  for update
  to authenticated
  using (auth_user_id = (select auth.uid()))
  with check (auth_user_id = (select auth.uid()));

-- 5. Tightly scoped RPC to resolve Employee ID -> Email during Login
--    without exposing employee_profiles rows to anonymous SELECT queries.
create or replace function public.resolve_employee_login_email(p_employee_id text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text;
begin
  if p_employee_id is null or char_length(trim(p_employee_id)) = 0 then
    return null;
  end if;

  select email into v_email
  from public.employee_profiles
  where lower(trim(employee_id)) = lower(trim(p_employee_id))
    and is_active = true
  limit 1;

  return v_email;
end;
$$;

revoke all on function public.resolve_employee_login_email(text) from public;
grant execute on function public.resolve_employee_login_email(text) to anon, authenticated;

-- 6. Private Storage Bucket for Employee Photographs (2 MB max, images only)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'employee-photos',
  'employee-photos',
  false,
  2097152,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Storage RLS Policies scoped by user folder: employee-photos/<auth_uid>/<filename>
drop policy if exists "employee_photos_select_own" on storage.objects;
create policy "employee_photos_select_own"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'employee-photos'
    and (select auth.uid())::text = (storage.foldername(name))[1]
  );

drop policy if exists "employee_photos_insert_own" on storage.objects;
create policy "employee_photos_insert_own"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'employee-photos'
    and (select auth.uid())::text = (storage.foldername(name))[1]
  );

drop policy if exists "employee_photos_update_own" on storage.objects;
create policy "employee_photos_update_own"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'employee-photos'
    and (select auth.uid())::text = (storage.foldername(name))[1]
  )
  with check (
    bucket_id = 'employee-photos'
    and (select auth.uid())::text = (storage.foldername(name))[1]
  );

drop policy if exists "employee_photos_delete_own" on storage.objects;
create policy "employee_photos_delete_own"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'employee-photos'
    and (select auth.uid())::text = (storage.foldername(name))[1]
  );
