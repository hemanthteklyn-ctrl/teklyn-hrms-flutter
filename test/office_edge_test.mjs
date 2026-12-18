import assert from 'node:assert/strict';
import {test} from 'node:test';

const environment = new Map([
  ['SUPABASE_URL', 'https://db.example'], ['SUPABASE_ANON_KEY', 'public-test'],
  ['GOOGLE_ROUTES_API_KEY', 'routes-test'], ['SUPABASE_SERVICE_ROLE_KEY', 'server-test'],
]);
let handler;
globalThis.Deno = {env: {get: key => environment.get(key)}, serve: fn => {handler = fn;}};
await import('../supabase/functions/office-route/index.ts');
const route = handler;
await import('../supabase/functions/remote-request-status/index.ts');
const status = handler;
const workspace = '00000000-0000-4000-8000-000000000001';
const request = () => new Request('https://app.example', {method: 'POST', headers: {authorization: 'Bearer test'}, body: JSON.stringify({workspace, latitude: 21.1, longitude: 71.7})});

test('route uses the office from the authenticated dashboard and returns route geometry and ETA', async () => {
  const coords = [[71.7, 21.1], [71.72, 21.12]];
  globalThis.fetch = async (url, options) => {
    if (url.includes('attendance_dashboard')) {
      assert.equal(options.headers.authorization, 'Bearer test');
      return Response.json({worksite: {latitude: 21.12, longitude: 71.72}});
    }
    assert.deepEqual(JSON.parse(options.body).destination.location.latLng, {latitude: 21.12, longitude: 71.72});
    return Response.json({routes: [{distanceMeters: 5000, duration: '600s', polyline: {geoJsonLinestring: {coordinates: coords}}}]});
  };
  assert.deepEqual(await (await route(request())).json(), {metres: 5000, seconds: 600, coordinates: coords});
});

test('network loss returns a retryable routing failure', async () => {
  globalThis.fetch = async () => {throw new Error('offline');};
  assert.equal((await route(request())).status, 503);
});

test('unknown member cannot read request status', async () => {
  globalThis.fetch = async url => {
    assert.ok(url.includes('verified_workspace_member'));
    return Response.json(null);
  };
  assert.equal((await status(request())).status, 403);
});

test('status lookup reads only the verified member and workspace', async () => {
  globalThis.fetch = async url => {
    if (url.includes('verified_workspace_member')) return Response.json('user_fixture');
    const query = new URL(url).searchParams;
    assert.equal(query.get('workspace_id'), 'eq.' + workspace);
    assert.equal(query.get('clerk_user_id'), 'eq.user_fixture');
    return Response.json([{status:'approved', requested_at:'2026-12-09'}]);
  };
  assert.equal((await (await status(request())).json()).latest.status, 'approved');
});
