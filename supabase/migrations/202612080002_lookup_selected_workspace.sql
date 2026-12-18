begin;

-- Existing installations stored only the ID returned by the code lookup.
create function public.lookup_workspace_selection(p_workspace_id uuid)
returns table (id uuid, name text, location text)
language sql stable security definer
set search_path = ''
as $$
  select w.id, w.name, w.location
  from public.workspaces as w
  where w.id = p_workspace_id and w.is_active;
$$;

revoke all on function public.lookup_workspace_selection(uuid) from public, anon, authenticated;
grant execute on function public.lookup_workspace_selection(uuid) to anon, authenticated;

commit;
