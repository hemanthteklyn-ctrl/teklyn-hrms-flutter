-- Read-only checks for 202612140001_employee_centre.sql. Run in SQL Editor.
-- All rows should return true. No employee document content is read.
with checks(name,ok) as (
  select 'Metadata columns', count(*)=7 from information_schema.columns
    where table_schema='public' and table_name='employee_documents'
    and column_name in ('id','title','workspace_id','clerk_user_id','created_at','object_path','status')
  union all select 'Metadata RLS',exists(select 1 from pg_class where oid=to_regclass('public.employee_documents') and relrowsecurity)
  union all select 'Metadata read only',has_table_privilege('authenticated',to_regclass('public.employee_documents'),'SELECT')
    and not has_table_privilege('authenticated',to_regclass('public.employee_documents'),'INSERT,UPDATE,DELETE')
    and not has_table_privilege('anon',to_regclass('public.employee_documents'),'SELECT,INSERT,UPDATE,DELETE')
  union all select 'Membership check',has_function_privilege('authenticated',to_regprocedure('public.verified_workspace_member(uuid)'),'EXECUTE')
  union all select 'Profile summary',has_function_privilege('authenticated',to_regprocedure('public.employee_centre(uuid)'),'EXECUTE')
    and not has_function_privilege('anon',to_regprocedure('public.employee_centre(uuid)'),'EXECUTE')
  union all select 'Employee list policy',exists(select 1 from pg_policies where schemaname='public'
    and tablename='employee_documents' and policyname='employee_document_list' and cmd='SELECT' and 'authenticated'=any(roles))
  union all select 'Private bucket',exists(select 1 from storage.buckets where id='employee-documents'
    and public=false and file_size_limit=20971520)
  union all select 'Storage RLS',exists(select 1 from pg_class where oid=to_regclass('storage.objects') and relrowsecurity)
  union all select 'Storage download policy',exists(select 1 from pg_policies where schemaname='storage'
    and tablename='objects' and policyname='employee_document_download' and cmd='SELECT' and 'authenticated'=any(roles))
)
select name,coalesce(ok,false) ok from checks order by 2,1;
