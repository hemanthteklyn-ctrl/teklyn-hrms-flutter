-- Run as a database administrator on a migrated test project.
begin;
do $$
declare
  ws uuid := gen_random_uuid();
  site uuid := gen_random_uuid();
  employee text := 'user_' || replace(ws::text, '-', '');
begin
  if exists (select 1 from public.attendance_worksites where selfie_required is not true)
    then raise exception 'Legacy optional site remains'; end if;
  insert into public.workspaces(id, company_code, name) values (ws, upper(ws::text), 'Selfie test');
  insert into public.workspace_memberships(workspace_id, clerk_user_id) values (ws, employee);
  perform set_config('request.jwt.claims', jsonb_build_object('sub',employee,'role','authenticated')::text, true);
  insert into public.attendance_worksites(id, workspace_id, name, latitude, longitude, radius_m, max_accuracy_m)
    values (site, ws, 'Selfie test', 23, 72, 100, 25);
  begin
    update public.attendance_worksites set selfie_required=false where id=site;
    raise exception 'Optional selfie was accepted';
  exception when check_violation then null;
  end;
  begin
    perform public.submit_attendance_check_in(ws,site,gen_random_uuid(),23,72,5,clock_timestamp());
    raise exception 'Missing selfie was accepted';
  exception when raise_exception then
    if sqlerrm <> 'selfie_required' then raise; end if;
  end;
  if exists(select 1 from public.attendance_sessions where workspace_id=ws)
    then raise exception 'Unexpected attendance'; end if;
  perform public.submit_attendance_check_in(ws,site,gen_random_uuid(),24,72,5,clock_timestamp(),true,'Remote test');
end;
$$;
rollback;
