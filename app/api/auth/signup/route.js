import { getSupabase } from '../../../../lib/supabase';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request) {
  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'פרטי ההרשמה אינם תקינים.' }, 400);

  const body = parsed.body;
  const email = typeof body?.email === 'string' ? body.email.trim().toLowerCase() : '';
  const password = typeof body?.password === 'string' ? body.password : '';
  const pending = body?.bookingSignup;
  const businessName = typeof pending?.business_name === 'string' ? pending.business_name.trim() : '';
  const slug = typeof pending?.slug === 'string' ? pending.slug.trim().toLowerCase() : '';
  const businessType = pending?.business_type;

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
      || password.length < 6 || password.length > 72
      || businessName.length < 2 || businessName.length > 120
      || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || slug.length > 63
      || !['barber', 'beauty', 'trainer', 'wellness'].includes(businessType)) {
    return json({ error: 'יש לבדוק את פרטי העסק והחשבון.' }, 400);
  }

  try {
    const supabase = getSupabase();
    const { data, error } = await supabase.auth.signUp({
      email,
      password,
      options: { data: { booking_signup: {
        business_name: businessName,
        slug,
        business_type: businessType,
      } } },
    });
    if (error) return json({ error: error.message }, 400);
    if (!data?.user) return json({ error: 'לא ניתן ליצור את החשבון כרגע.' }, 503);
    return json({
      user: { id: data.user.id },
      hasSession: Boolean(data.session),
    });
  } catch {
    return json({ error: 'שירות ההרשמה אינו זמין כרגע.' }, 503);
  }
}
