begin;

create table public.workspaces (
  id uuid primary key default gen_random_uuid(),
  company_code text not null unique check (company_code ~ '^[A-Z0-9][A-Z0-9-]{2,63}$'),
  name text not null check (length(trim(name)) > 0),
  location text,
  is_active boolean not null default true
);

create table public.workspace_memberships (
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  clerk_user_id text not null check (left(clerk_user_id, 5) = 'user_'),
  is_active boolean not null default true,
  primary key (workspace_id, clerk_user_id)
);

alter table public.workspaces enable row level security;
alter table public.workspace_memberships enable row level security;
revoke all on public.workspaces, public.workspace_memberships from public, anon, authenticated;
grant select, insert, update, delete on public.workspaces, public.workspace_memberships to service_role;

-- A company code exposes only the information needed for the confirmation card.
create function public.lookup_workspace_by_code(p_code text)
returns table (id uuid, name text, location text)
language sql stable security definer
set search_path = ''
as $$
  select w.id, w.name, w.location
  from public.workspaces as w
  where w.company_code = upper(btrim(p_code)) and w.is_active;
$$;

revoke all on function public.lookup_workspace_by_code(text) from public, anon, authenticated;
grant execute on function public.lookup_workspace_by_code(text) to anon, authenticated;

-- The employee identity comes from the authenticated Clerk JWT on this request.
create function public.verified_workspace_member(p_workspace_id uuid)
returns text
language sql stable security definer
set search_path = ''
as $$
  select m.clerk_user_id
  from public.workspace_memberships as m
  join public.workspaces as w on w.id = m.workspace_id
  where m.workspace_id = p_workspace_id
    and m.clerk_user_id = (select auth.jwt() ->> 'sub')
    and m.is_active and w.is_active;
$$;

revoke all on function public.verified_workspace_member(uuid) from public, anon, authenticated;
grant execute on function public.verified_workspace_member(uuid) to authenticated;

commit;
