import { createClient } from '@supabase/supabase-js';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';
import { sanitizeOnboardingDraft } from '../../../../lib/onboardingDraft.mjs';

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
  const onboardingDraft=sanitizeOnboardingDraft(pending?.onboarding_draft);

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
      || password.length < 6 || password.length > 72
      || businessName.length < 2 || businessName.length > 120
      || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || slug.length > 63
      || !['barber', 'beauty', 'trainer', 'wellness'].includes(businessType)) {
    return json({ error: 'יש לבדוק את פרטי העסק והחשבון.' }, 400);
  }

  try {
    const url=process.env.NEXT_PUBLIC_SUPABASE_URL;
    const anonKey=process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    if (!url || !anonKey) return json({ error: 'שירות ההרשמה אינו מוגדר.' }, 503);
    const serviceRoleKey=process.env.SUPABASE_SERVICE_ROLE_KEY;
    if (serviceRoleKey) {
      const admin=createClient(url,serviceRoleKey,{auth:{persistSession:false,autoRefreshToken:false}});
      const { data: duplicate }=await admin.from('profiles').select('id').eq('slug',slug).limit(1).maybeSingle();
      if (duplicate) return json({ error:'כתובת העמוד כבר תפוסה. בחרו כתובת אחרת.' },409);
    }
    const supabase=createClient(url,anonKey,{auth:{persistSession:false,autoRefreshToken:false}});
    const { data, error } = await supabase.auth.signUp({
      email,
      password,
      options: { data: { booking_signup: {
        business_name: businessName,
        slug,
        business_type: businessType,
        onboarding_draft: onboardingDraft,
      } } },
    });
    if (error) return json({ error: error.message }, 400);
    if (!data?.user) return json({ error: 'לא ניתן ליצור את החשבון כרגע.' }, 503);
    if (serviceRoleKey && url.startsWith('http://127.0.0.1:55421')) {
      const confirmed=await fetch(`${url.replace(/\/$/, '')}/auth/v1/admin/users/${data.user.id}`,{
        method:'PUT',
        headers:{apikey:serviceRoleKey,Authorization:`Bearer ${serviceRoleKey}`,'content-type':'application/json'},
        body:JSON.stringify({email_confirm:true}),
      });
      if (!confirmed.ok) {
        return json({ error: 'החשבון נוצר אך האימות לא הושלם.' }, 409);
      }
    }
    return json({
      user: { id: data.user.id },
      hasSession: Boolean(data.session),
      accessToken: data.session?.access_token || null,
      refreshToken: data.session?.refresh_token || null,
    });
  } catch (error) {
    console.error('auth_signup_exception', { name:error instanceof Error?error.name:null, message:error instanceof Error?error.message:null, stack:error instanceof Error?error.stack?.split('\n').slice(0,4).join(' | '):null });
    return json({ error: 'שירות ההרשמה אינו זמין כרגע.' }, 503);
  }
}
