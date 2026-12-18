// Only return the latest status belonging to the verified workspace member.
Deno.serve(async (req) => {
  const cors = {"Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, x-region"};
  if (req.method === "OPTIONS") return new Response(null, {status: 204, headers: cors});
  const reply = (value: unknown, status = 200) => Response.json(value, {status, headers: {...cors, "Cache-Control": "no-store"}});
  if (req.method !== "POST") return reply({}, 405);
  const token = req.headers.get("Authorization");
  if (!token?.startsWith("Bearer ")) return reply({}, 401);
  const body = await req.json().catch(() => null);
  if (!body || typeof body.workspace !== "string" || !/^[a-f0-9-]{36}$/i.test(body.workspace)) return reply({}, 400);
  const base = Deno.env.get("SUPABASE_URL") + "/rest/v1/";
  try {
    const membership = await fetch(base + "rpc/verified_workspace_member", {
      method: "POST", headers: {Authorization: token, apikey: Deno.env.get("SUPABASE_ANON_KEY")!, "Content-Type": "application/json"},
      body: JSON.stringify({p_workspace_id: body.workspace}), signal: AbortSignal.timeout(8000),
    });
    if (!membership.ok) return reply({}, 403);
    const employee = await membership.json();
    if (typeof employee !== "string" || !employee.startsWith("user_")) return reply({}, 403);
    const params = new URLSearchParams({select: "status,requested_at", workspace_id: "eq." + body.workspace,
      clerk_user_id: "eq." + employee, order: "requested_at.desc", limit: "1"});
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const rows = await fetch(base + "remote_check_in_requests?" + params, {
      headers: {apikey: key, Authorization: "Bearer " + key}, signal: AbortSignal.timeout(8000),
    });
    if (!rows.ok) return reply({}, 503);
    return reply({latest: (await rows.json())[0] ?? null});
  } catch {
    return reply({}, 503);
  }
});
