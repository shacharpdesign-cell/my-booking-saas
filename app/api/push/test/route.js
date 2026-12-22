import { createClient } from '@supabase/supabase-js';
import { sendWebPush } from '../../../../lib/webPush.mjs';

export const runtime = 'nodejs';

function bearer(request) {
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(request.headers.get('authorization') || '');
  return match?.[1] || null;
}

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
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
  try { body = await request.json(); } catch { body = {}; }
  const subscriptionId = typeof body?.subscriptionId === 'string' ? body.subscriptionId : null;
  let query = supabase
    .from('owner_push_subscriptions')
    .select('id,endpoint,p256dh,auth')
    .eq('profile_id', user.id)
    .eq('status', 'active')
    .limit(subscriptionId ? 1 : 50);
  if (subscriptionId) query = query.eq('id', subscriptionId);
  const { data: subscriptions, error: subscriptionError } = await query;
  if (subscriptionError) return json({ error: 'Push subscription service is unavailable.' }, 503);
  if (!subscriptions?.length) return json({ error: 'No active notification device.' }, 404);

  if (process.env.PILOT_MAINTENANCE_MODE === 'true'
      || process.env.WEB_PUSH_EXTERNAL_DELIVERY_ENABLED !== 'true') {
    return json({
      delivered: false,
      status: 'disabled',
      message: 'בדיקה פנימית בלבד: משלוח Web Push חיצוני מושבת כרגע.',
    }, 503);
  }

  const payload = {
    title: 'MyBooking - בדיקה',
    body: 'הודעת בדיקה התקבלה בהצלחה.',
    tag: 'mybooking-test',
    url: '/panel',
  };

  let sent = 0;
  for (const subscription of subscriptions) {
    const result = await sendWebPush({
      endpoint: subscription.endpoint,
      keys: { p256dh: subscription.p256dh, auth: subscription.auth },
    }, payload);

    await supabase.from('push_delivery_attempts').insert({
      profile_id: user.id,
      subscription_id: subscription.id,
      payload_hash: Buffer.from(JSON.stringify(payload)).toString('base64').slice(0, 500),
      status: result.status,
      attempt_count: 1,
      status_code: result.statusCode || null,
      last_error: result.error || null,
    });

    if (result.status === 'expired') {
      await supabase
        .from('owner_push_subscriptions')
        .update({ status: 'expired', updated_at: new Date().toISOString() })
        .eq('id', subscription.id)
        .eq('profile_id', user.id);
    }
    if (result.status === 'sent') sent += 1;
  }

  return json({ delivered: sent > 0, sent, status: sent > 0 ? 'sent' : 'failed' });
}
