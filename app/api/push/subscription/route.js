import { createClient } from '@supabase/supabase-js';
import { validatePushEndpoint } from '../../../../lib/webPushPolicy.mjs';

export const runtime = 'nodejs';

function bearer(request) {
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(request.headers.get('authorization') || '');
  return match?.[1] || null;
}

function json(body, status = 200) {
  return Response.json(body, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
  });
}

function authenticatedClient(request) {
  const token = bearer(request);
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!token || !url || !anonKey) return null;
  return createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
}

async function validEndpoint(value) {
  const result = await validatePushEndpoint(value);
  return result.valid;
}

export async function GET(request) {
  const supabase = authenticatedClient(request);
  if (!supabase) return json({ error: 'Authentication required.' }, 401);
  const { data: { user }, error } = await supabase.auth.getUser(bearer(request));
  if (error || !user) return json({ error: 'Authentication required.' }, 401);

  const { data, error: queryError } = await supabase
    .from('owner_push_subscriptions')
    .select('id,device_name,user_agent,status,last_seen_at,created_at,updated_at')
    .eq('profile_id', user.id)
    .neq('status', 'revoked')
    .order('updated_at', { ascending: false });
  if (queryError) return json({ error: 'Push subscription service is unavailable.' }, 503);
  return json({ subscriptions: data || [] });
}

export async function POST(request) {
  const supabase = authenticatedClient(request);
  if (!supabase) return json({ error: 'Authentication required.' }, 401);
  const token = bearer(request);
  const { data: { user }, error } = await supabase.auth.getUser(token);
  if (error || !user) return json({ error: 'Authentication required.' }, 401);

  let body;
  try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  const endpoint = body?.subscription?.endpoint;
  const p256dh = body?.subscription?.keys?.p256dh;
  const auth = body?.subscription?.keys?.auth;
  const deviceName = typeof body?.deviceName === 'string' ? body.deviceName.trim().slice(0, 80) : null;
  if (!(await validEndpoint(endpoint)) || typeof p256dh !== 'string' || p256dh.length > 512
      || typeof auth !== 'string' || auth.length > 512) {
    return json({ error: 'Invalid push subscription.' }, 400);
  }

  const { data, error: upsertError } = await supabase
    .from('owner_push_subscriptions')
    .upsert({
      profile_id: user.id,
      endpoint,
      p256dh,
      auth,
      device_name: deviceName,
      user_agent: String(request.headers.get('user-agent') || '').slice(0, 500),
      status: 'active',
      revoked_at: null,
      last_seen_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    }, { onConflict: 'profile_id,endpoint' })
    .select('id,device_name,status,created_at')
    .single();
  if (upsertError) return json({ error: 'Push subscription could not be saved.' }, 503);
  return json({ subscription: data });
}

export async function DELETE(request) {
  const supabase = authenticatedClient(request);
  if (!supabase) return json({ error: 'Authentication required.' }, 401);
  const token = bearer(request);
  const { data: { user }, error } = await supabase.auth.getUser(token);
  if (error || !user) return json({ error: 'Authentication required.' }, 401);

  let body;
  try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  const id = body?.id;
  if (typeof id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id)) {
    return json({ error: 'Invalid subscription.' }, 400);
  }

  const { error: revokeError } = await supabase
    .from('owner_push_subscriptions')
    .update({ status: 'revoked', revoked_at: new Date().toISOString(), updated_at: new Date().toISOString() })
    .eq('id', id)
    .eq('profile_id', user.id);
  if (revokeError) return json({ error: 'Push subscription could not be removed.' }, 503);
  return json({ revoked: true });
}
