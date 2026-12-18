// Resolve the destination with the same employee-scoped RPC used by the app.
Deno.serve(async (req) => {
  const cors = {"Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, x-region"};
  if (req.method === "OPTIONS") return new Response(null, {status: 204, headers: cors});
  const reply = (body: unknown, status = 200) => Response.json(body, {status, headers: cors});
  if (req.method !== "POST") return reply({error: "POST required"}, 405);
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({error: "Sign in required"}, 401);
  const body = await req.json().catch(() => null);
  if (!body || typeof body.workspace !== "string" ||
      !Number.isFinite(body.latitude) || Math.abs(body.latitude) > 90 ||
      !Number.isFinite(body.longitude) || Math.abs(body.longitude) > 180) {
    return reply({error: "Invalid origin or workspace"}, 400);
  }
  try {
    const dashboard = await fetch(Deno.env.get("SUPABASE_URL") + "/rest/v1/rpc/attendance_dashboard", {
      method: "POST", headers: {authorization, apikey: Deno.env.get("SUPABASE_ANON_KEY")!, "Content-Type": "application/json"},
      body: JSON.stringify({p_workspace_id: body.workspace}), signal: AbortSignal.timeout(8000),
    });
    if (!dashboard.ok) return reply({error: "Workspace unavailable"}, 403);
    const site = (await dashboard.json()).worksite;
    if (!site) return reply({error: "Office unavailable"}, 404);
    const waypoint = (latitude: number, longitude: number) => ({location: {latLng: {latitude, longitude}}});
    const apiKey = Deno.env.get("GOOGLE_ROUTES_API_KEY");
    if (!apiKey) return reply({error: "Routing not configured"}, 503);
    const google = await fetch("https://routes.googleapis.com/directions/v2:computeRoutes", {
      method: "POST", headers: {"Content-Type": "application/json", "X-Goog-Api-Key": apiKey,
        "X-Goog-FieldMask": "routes.distanceMeters,routes.duration,routes.polyline.geoJsonLinestring"},
      body: JSON.stringify({origin: waypoint(body.latitude, body.longitude),
        destination: waypoint(site.latitude, site.longitude), travelMode: "DRIVE",
        polylineEncoding: "GEO_JSON_LINESTRING"}), signal: AbortSignal.timeout(8000),
    });
    if (!google.ok) return reply({error: "Directions unavailable"}, 502);
    const route = (await google.json()).routes?.[0];
    const coordinates = route?.polyline?.geoJsonLinestring?.coordinates;
    if (!coordinates?.length) return reply({error: "No driving route"}, 404);
    return reply({coordinates, metres: route.distanceMeters, seconds: parseFloat(route.duration)});
  } catch {
    return reply({error: "Routing service unavailable"}, 503);
  }
});
