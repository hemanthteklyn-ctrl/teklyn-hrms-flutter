// Run from the project root with @electric-sql/pglite on NODE_PATH.
const assert = require('node:assert/strict');
const { readFileSync, readdirSync } = require('node:fs');
const { randomUUID } = require('node:crypto');
const { PGlite } = require('@electric-sql/pglite');

(async () => {
  const db = new PGlite();
  try {
    await db.exec("create role anon; create role authenticated; create role service_role bypassrls; create schema auth; create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('sub',current_setting('test.subject')) $$; create schema storage; create table storage.buckets(id text primary key,name text,public bool,file_size_limit int,allowed_mime_types text[]); create table storage.objects(bucket_id text,name text,primary key(bucket_id,name)); alter table storage.objects enable row level security; grant usage on schema storage to authenticated; grant insert,select on storage.objects to authenticated;");
    for (const f of readdirSync('supabase/migrations').filter(f=>f>='202612080001').sort()) {
      await db.exec(readFileSync('supabase/migrations/'+f,'utf8'));
    }
    const w=randomUUID(),other=randomUUID();
    await db.query("insert into workspaces(id,name,company_code) values($1,'First','ONE'),($2,'Other','TWO')",[w,other]);
    await db.query("insert into workspace_memberships values($1,'user_a'),($1,'user_b')",[w]);
    await db.query("insert into employee_details(workspace_id,clerk_user_id,manager) values($1,'user_a','Manager')",[w]);
    for(const [ws,user,name] of [[w,'user_a','private'],[w,null,'shared'],[other,null,'outside']]){
      const path=ws+'/'+name+'.pdf';
      await db.query('insert into employee_documents(workspace_id,clerk_user_id,title,object_path) values($1,$2,$3,$4)',[ws,user,name,path]);
      await db.query("insert into storage.objects values('employee-documents',$1)",[path]);
    }
    await db.query("insert into employee_notifications(workspace_id,clerk_user_id,category,title,body,target,work_date) select $1,unnest(array['user_a','user_b']),'reminders','Reminder','Check out','attendance',current_date",[w]);
    const files=async()=> (await db.query('select name from storage.objects order by name')).rows.map(r=>r.name);
    const overview=async()=> (await db.query('select employee_centre($1) as result',[w])).rows[0].result;
    const save=async fields=>(await db.query('select save_employee_contact($1,$2) as result',[w,JSON.stringify(fields)])).rows[0].result;
    await db.exec("set role authenticated; set test.subject='user_a'");
    assert.deepEqual(await files(),[w+'/private.pdf',w+'/shared.pdf']);
    assert.equal((await save({mobile:'+919876543210',address:'Home'})).manager,'Manager');
    assert.equal((await overview()).details.address,'Home');
    const photo=w+'/user_a/'+randomUUID()+'.jpg';
    await db.query("insert into storage.objects values('employee-avatars',$1)",[photo]);
    await save({avatar:photo,mobile:'+919876543210'});
    assert.equal((await overview()).details.avatar,photo);
    await assert.rejects(save({avatar:w+'/user_b/'+randomUUID()+'.jpg'}),/invalid_photo/);
    await assert.rejects(save({mobile:'invalid'}),/invalid_contact/);
    await assert.rejects(db.query("insert into storage.objects values('employee-documents',$1)",[w+'/unauthorized.pdf']),{code:'42501'});
    await assert.rejects(save({manager:'Self'}),/invalid_contact_fields/);
    await assert.rejects(db.query('select employee_centre($1)',[other]),/workspace_access_denied/);
    await assert.rejects(db.exec("update employee_details set manager='Self'"),{code:'42501'});
    assert.equal((await overview()).unread,1);
    await db.query('select read_employee_notifications($1)',[w]);
    assert.equal((await overview()).unread,0);
    await db.exec("set test.subject='user_b'");
    assert.equal((await overview()).unread,1);
    assert.equal((await overview()).details,null);
    await assert.rejects(save({avatar:photo}),/invalid_photo/);
    assert.deepEqual(await files(),[w+'/shared.pdf']);
    await db.exec("reset role; update workspace_memberships set is_active=false; set role authenticated");
    assert.deepEqual(await files(),[]);
    await assert.rejects(save({address:'Home'}),/workspace_access_denied/);
    console.log('Passed employee profile, inbox, document RLS and revoked membership checks.');
  } finally { await db.close(); }
})().catch(e=>{console.error(e);process.exitCode=1;});
