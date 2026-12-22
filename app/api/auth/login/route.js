import { createClient } from '@supabase/supabase-js';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request) {
  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'פרטי ההתחברות אינם תקינים.' }, 400);

  const email = typeof parsed.body?.email === 'string' ? parsed.body.email.trim().toLowerCase() : '';
  const password = typeof parsed.body?.password === 'string' ? parsed.body.password : '';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || password.length < 6 || password.length > 72) {
    return json({ error: 'יש להזין אימייל וסיסמה תקינים.' }, 400);
  }

  try {
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
    const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    if (!url || !anonKey) return json({ error: 'שירות ההתחברות אינו מוגדר.' }, 503);
    const response = await fetch(`${url.replace(/\/$/, '')}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: { apikey: anonKey, Authorization: `Bearer ${anonKey}`, 'content-type': 'application/json' },
      body: JSON.stringify({ email, password }),
      cache: 'no-store',
    });
    const data = await response.json();
    if (!response.ok || !data?.access_token || !data?.refresh_token || !data?.user) {
      return json({ error: 'האימייל או הסיסמה אינם נכונים.' }, 401);
    }

    const authenticatedClient = createClient(url, anonKey, {
      auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
      global: { headers: { Authorization: `Bearer ${data.access_token}` } },
    });
    const { data: authData, error: authError } = await authenticatedClient.auth.getUser(data.access_token);
    if (authError || !authData.user) return json({ error: 'לא ניתן לאמת את החשבון.' }, 401);

    return json({
      accessToken: data.access_token,
      refreshToken: data.refresh_token,
      user: { id: authData.user.id, user_metadata: authData.user.user_metadata },
    });
  } catch {
    return json({ error: 'שירות ההתחברות אינו זמין כרגע.' }, 503);
  }
}
