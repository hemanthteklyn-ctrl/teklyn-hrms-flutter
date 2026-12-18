-- ============================================================================
-- Phase 4 Migration: Duplicate Availability RPC & Server-Enforced Dual
-- Verification Activation Guard on public.employee_profiles
-- Target: Supabase PostgreSQL (execute via Supabase Dashboard -> SQL Editor)
-- ============================================================================

-- 1. Tightly scoped RPC to check Employee ID, Email, and Mobile availability
--    without opening SELECT privileges on employee_profiles or auth.users.
create or replace function public.check_employee_registration_availability(
  p_employee_id text default null,
  p_email text default null,
  p_mobile_number text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_emp_id text := nullif(lower(trim(coalesce(p_employee_id, ''))), '');
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_mobile_digits text := nullif(ltrim(trim(coalesce(p_mobile_number, '')), '+'), '');
  v_emp_id_available boolean := true;
  v_email_available boolean := true;
  v_mobile_available boolean := true;
  v_already_registered boolean := false;
begin
  if v_emp_id is not null then
    v_emp_id_available := not exists (
      select 1
      from public.employee_profiles ep
      where lower(trim(ep.employee_id)) = v_emp_id
        and (v_uid is null or ep.auth_user_id <> v_uid)
    );
  end if;

  if v_email is not null then
    v_email_available := not exists (
      select 1
      from public.employee_profiles ep
      where lower(trim(ep.email)) = v_email
        and (v_uid is null or ep.auth_user_id <> v_uid)
    ) and not exists (
      select 1
      from auth.users u
      where lower(trim(coalesce(u.email, ''))) = v_email
        and u.email_confirmed_at is not null
        and (v_uid is null or u.id <> v_uid)
    );
  end if;

  if v_mobile_digits is not null then
    v_mobile_available := not exists (
      select 1
      from public.employee_profiles ep
      where ltrim(trim(ep.mobile_number), '+') = v_mobile_digits
        and (v_uid is null or ep.auth_user_id <> v_uid)
    ) and not exists (
      select 1
      from auth.users u
      where ltrim(trim(coalesce(u.phone, '')), '+') = v_mobile_digits
        and u.phone_confirmed_at is not null
        and (v_uid is null or u.id <> v_uid)
    );
  end if;

  if v_uid is not null then
    v_already_registered := exists (
      select 1
      from public.employee_profiles ep
      where ep.auth_user_id = v_uid
    );
  end if;

  return jsonb_build_object(
    'employee_id_available', v_emp_id_available,
    'email_available', v_email_available,
    'mobile_available', v_mobile_available,
    'already_registered', v_already_registered
  );
end;
$$;

revoke all on function public.check_employee_registration_availability(text, text, text) from public;
grant execute on function public.check_employee_registration_availability(text, text, text) to anon, authenticated;

-- 2. Enforce that both Email OTP and Mobile SMS OTP are verified in auth.users
--    before activating a newly inserted employee_profiles record.
create or replace function public.handle_employee_profiles_before_write()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_jwt_role text := coalesce(auth.role(), '');
  v_auth_email text;
  v_auth_email_confirmed_at timestamptz;
  v_auth_phone text;
  v_auth_phone_confirmed_at timestamptz;
  v_email_verified boolean := false;
  v_phone_verified boolean := false;
begin
  new.employee_id := trim(new.employee_id);
  new.full_name := trim(new.full_name);
  new.email := lower(trim(new.email));
  new.mobile_number := trim(new.mobile_number);
  new.address := trim(new.address);

  if tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;

  if v_jwt_role in ('anon', 'authenticated') then
    select
      u.email,
      u.email_confirmed_at,
      u.phone,
      u.phone_confirmed_at
    into
      v_auth_email,
      v_auth_email_confirmed_at,
      v_auth_phone,
      v_auth_phone_confirmed_at
    from auth.users u
    where u.id = new.auth_user_id;

    if not found then
      raise exception 'Authenticated user record not found for employee profile.'
        using errcode = 'P0001';
    end if;

    v_email_verified := (
      v_auth_email_confirmed_at is not null
      and lower(trim(coalesce(v_auth_email, ''))) = new.email
    );
    v_phone_verified := (
      v_auth_phone_confirmed_at is not null
      and ltrim(trim(coalesce(v_auth_phone, '')), '+') = ltrim(new.mobile_number, '+')
    );

    if tg_op = 'INSERT' then
      if not (v_email_verified and v_phone_verified) then
        raise exception 'Both Email OTP and Mobile SMS OTP verification are required before activating employee registration.'
          using errcode = 'P0001';
      end if;

      new.email_verified := true;
      new.phone_verified := true;
      new.is_active := true;
    elsif tg_op = 'UPDATE' then
      new.id := old.id;
      new.auth_user_id := old.auth_user_id;
      new.created_at := old.created_at;
      new.email_verified := v_email_verified;
      new.phone_verified := v_phone_verified;
      new.is_active := case
        when v_email_verified and v_phone_verified then old.is_active
        else false
      end;
    end if;
  end if;

  return new;
end;
$$;
