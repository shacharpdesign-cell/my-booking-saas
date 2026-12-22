import { createClient } from '@supabase/supabase-js';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request) {
  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'פרטי ההשלמה אינם תקינים.' }, 400);

  const authorization = request.headers.get('authorization') || '';
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(authorization);
  if (!match) return json({ error: 'Authentication required.' }, 401);

  const pending = parsed.body?.bookingSignup;
  const name = typeof pending?.business_name === 'string' ? pending.business_name.trim() : '';
  const slug = typeof pending?.slug === 'string' ? pending.slug.trim().toLowerCase() : '';
  const type = pending?.business_type;
  if (name.length < 2 || name.length > 120
      || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || slug.length > 63
      || !['barber', 'beauty', 'trainer', 'wellness'].includes(type)) {
    return json({ error: 'פרטי פתיחת העסק אינם תקינים.' }, 400);
  }

  try {
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
    const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    if (!url || !anonKey) return json({ error: 'שירות ההרשמה אינו מוגדר.' }, 503);
    const supabase = createClient(url, anonKey, {
      auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
      global: { headers: { Authorization: `Bearer ${match[1]}` } },
    });
    const { data: { user }, error: authError } = await supabase.auth.getUser(match[1]);
    if (authError || !user) return json({ error: 'Authentication required.' }, 401);

    const { data: completed, error: completionError } = await supabase.rpc('complete_owner_onboarding', {
      p_business_name:name,
      p_slug:slug,
      p_business_type:type,
    });
    if (completionError) {
      console.error('owner_onboarding_rpc_failed', { code:completionError.code || null, message:completionError.message || null });
      return json({ error: 'פתיחת העסק לא הושלמה.' }, 409);
    }
    if (completed !== true) return json({ error: 'פתיחת העסק לא הושלמה.' }, 409);
    return json({ completed: true });

  } catch {
    return json({ error: 'שירות פתיחת העסק אינו זמין כרגע.' }, 503);
  }
}
