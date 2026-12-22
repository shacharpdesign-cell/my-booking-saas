import { createClient } from '@supabase/supabase-js';

export const runtime = 'nodejs';

function bearer(request) {
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(request.headers.get('authorization') || '');
  return match?.[1] || null;
}

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' } });
}

export async function POST(request) {
  const token = bearer(request);
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!token || !url || !anonKey) return json({ error: 'Authentication required.' }, 401);

  const supabase = createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: { user }, error } = await supabase.auth.getUser(token);
  if (error || !user) return json({ error: 'Authentication required.' }, 401);

  let body;
  try { body = await request.json(); } catch { return json({ error: 'Invalid request.' }, 400); }
  const endpoint = typeof body?.endpoint === 'string' ? body.endpoint : '';
  if (!endpoint || endpoint.length > 2048) return json({ error: 'Invalid push endpoint.' }, 400);

  const { error: revokeError } = await supabase
    .from('owner_push_subscriptions')
    .update({ status: 'revoked', revoked_at: new Date().toISOString(), updated_at: new Date().toISOString() })
    .eq('profile_id', user.id)
    .eq('endpoint', endpoint);
  if (revokeError) return json({ error: 'Push session could not be cleaned up.' }, 503);
  return json({ revoked: true });
}
