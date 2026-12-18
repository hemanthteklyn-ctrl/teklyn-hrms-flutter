-- Run as project administrator in Supabase SQL Editor. One read-only statement.
-- All rows should show ok = true. Reads metadata only, never employee records.
with rpc(signature, names, defaults, many) as (
 values
 ('employee_requests_overview(uuid)', 'p_workspace_id', 0, false),
 ('employee_leave_quote(uuid,text,date,date,text)', 'p_workspace_id,p_code,p_start,p_end,p_half', 1, false),
 ('employee_mileage_quote(uuid,date,text)', 'p_workspace_id,p_date,p_vehicle', 0, false),
 ('submit_employee_request(uuid,uuid,jsonb,uuid)', 'p_workspace_id,p_operation,p_fields,p_existing', 1, false),
 ('change_employee_request(uuid,uuid,text,text,timestamptz)', 'p_workspace_id,p_id,p_status,p_note,p_expected_submission', 2, false),
 ('pending_employee_requests(uuid)', 'p_workspace_id', 0, true)
), api as (
 select r.*, p.oid, p.prosecdef, p.prorettype, p.proretset, p.pronargdefaults,
        array_to_string(p.proargnames, ',') actual_names,
        has_function_privilege('authenticated',p.oid,'EXECUTE') auth_exec,
        has_function_privilege('anon',p.oid,'EXECUTE') anon_exec
 from rpc r left join pg_proc p on p.oid=to_regprocedure('public.'||r.signature)
), checks as (
 select 'RPC' category, signature object_name,
        oid is not null and actual_names=names and pronargdefaults=defaults
        and prorettype='jsonb'::regtype and proretset=many and prosecdef
        and auth_exec and not anon_exec ok,
        case when oid is null then 'Missing exact signature' else
          format('args=%s defaults=%s authenticated=%s anon=%s definer=%s',
            actual_names,pronargdefaults,auth_exec,anon_exec,prosecdef) end detail
 from api
 union all
 select 'Table',t.name,c.oid is not null and c.relrowsecurity and
        not has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE') and
        not has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE'),
        case when c.oid is null then 'Missing' else 'RLS required, no direct app access' end
 from unnest(array['leave_types','leave_entitlements','expense_policies','mileage_rates',
      'employee_requests','employee_request_days','employee_request_events']) t(name)
 left join pg_class c on c.oid=to_regclass('public.'||t.name)
 union all
 select 'Function',f.name,to_regprocedure('public.'||f.name) is not null,'Required helper'
 from unnest(array['verified_workspace_member(uuid)','customer_workspace_zone(uuid)',
   'attendance_journey_edges(uuid,text,date)','attendance_day_record(uuid,text,date,timestamptz,text)',
   'attendance_day_record_before_requests(uuid,text,date,timestamptz,text)',
   'request_balance(uuid,text,text,integer)','request_workdays(uuid,date,date)',
   'request_payload(uuid)','request_file_access(text,boolean)']) f(name)
 union all
 select 'Column',a.name,exists(select 1 from information_schema.columns
 where table_schema='public' and table_name='attendance_leave_records' and column_name=a.name),
 'attendance_leave_records' from unnest(array['half_period','employee_request_id']) a(name)
 union all
 select 'Storage','employee-request-files',exists(select 1 from storage.buckets
 where id='employee-request-files' and not public and file_size_limit=5242880),'Private bucket, 5 MiB'
 union all
 select 'Storage',s.name,exists(select 1 from pg_policies
 where schemaname='storage' and tablename='objects' and policyname=s.name
 and cmd=s.action and 'authenticated'=any(roles)),s.action
 from (values ('Upload employee request evidence','INSERT'),('Read authorised request evidence','SELECT')) s(name,action)
)
select category,object_name,coalesce(ok,false) as ok,detail from checks order by 3,1,2;
