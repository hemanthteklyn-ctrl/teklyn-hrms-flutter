begin;

-- The existing check-in RPC derives the object path from verified membership
-- and request_id. Make its selfie branch unconditional for all worksites.
alter table public.attendance_worksites alter column selfie_required set default true;
update public.attendance_worksites set selfie_required = true where not selfie_required;
alter table public.attendance_worksites add constraint attendance_selfie_mandatory
  check (selfie_required is true);

-- Keep the existing member-scoped INSERT policy and immutable object paths.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('attendance-selfies', 'attendance-selfies', false, 5242880, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg'];

-- Record the storage fingerprint only for new sessions. Identical uploads
-- with a different request ID cannot be used for a second session.
alter table public.attendance_sessions add column selfie_etag text;
create unique index attendance_selfie_once on public.attendance_sessions
  (workspace_id, clerk_user_id, selfie_etag) where selfie_etag is not null;

create function public.require_attendance_selfie()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  expected text := new.workspace_id::text || '/' || new.clerk_user_id ||
                   '/' || new.request_id::text || '.jpg';
begin
  if new.evidence_path is distinct from expected then
    raise exception 'selfie_required';
  end if;
  select nullif(trim(both '"' from coalesce(o.metadata->>'eTag', o.metadata->>'etag')), '')
    into new.selfie_etag
    from storage.objects o
    where o.bucket_id = 'attendance-selfies' and o.name = expected
      and o.created_at >= clock_timestamp() - interval '5 minutes'
      and o.metadata->>'mimetype' = 'image/jpeg'
      and (o.metadata->>'size')::bigint between 1 and 5242880;
  if new.selfie_etag is null or exists (
    select 1 from public.attendance_sessions s
    where s.workspace_id = new.workspace_id and s.clerk_user_id = new.clerk_user_id
      and s.selfie_etag = new.selfie_etag
  ) then
    raise exception 'selfie_required';
  end if;
  return new;
end;
$$;

revoke all on function public.require_attendance_selfie() from public, anon, authenticated;
-- INSERT only: historical punches and checkout of old sessions stay valid.
create trigger enforce_attendance_selfie before insert on public.attendance_sessions
  for each row execute function public.require_attendance_selfie();

commit;
