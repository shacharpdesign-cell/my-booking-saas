import { createClient } from '@supabase/supabase-js';
import { readMutationJson } from '../../../lib/requestLimits.mjs';
import { getMorningEnvironmentConfig, MorningProviderAdapter } from '../../../lib/morningProvider.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers:{ 'Cache-Control':'no-store','Referrer-Policy':'no-referrer' } });
}

async function authorizedContext(request) {
  const authorization = request.headers.get('authorization') || '';
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(authorization);
  if (!match) return { response:json({ error:'Authentication required.' }, 401) };
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !anonKey) return { response:json({ error:'Billing API is not configured.' }, 503) };
  const supabase = createClient(url, anonKey, {
    auth:{ autoRefreshToken:false,persistSession:false,detectSessionInUrl:false },
    global:{ headers:{ Authorization:`Bearer ${match[1]}` } },
  });
  const { data:{ user }, error } = await supabase.auth.getUser(match[1]);
  if (error || !user) return { response:json({ error:'Authentication required.' }, 401) };
  return { supabase, user };
}

async function isPlatformAdmin(supabase) {
  const { data, error } = await supabase.rpc('platform_admin_check');
  return { ok:data === true && !error, error };
}

export async function GET(request) {
  const context = await authorizedContext(request);
  if (context.response) return context.response;
  const action = new URL(request.url).searchParams.get('action') || 'owner';

  if (action === 'owner') {
    const [{ data:subscription, error:subscriptionError }, { data:payments, error:paymentsError }, { data:documents, error:documentsError }] = await Promise.all([
      context.supabase.from('business_subscriptions').select('*').eq('profile_id', context.user.id).maybeSingle(),
      context.supabase.from('payment_transactions').select('id,status,amount_minor,currency,provider,provider_transaction_id,billing_period,source,is_verified,created_at').eq('profile_id', context.user.id).order('created_at',{ ascending:false }).limit(100),
      context.supabase.from('billing_accounting_documents').select('id,provider_document_ref,document_number,document_type,amount_minor,currency,viewing_url,created_at').eq('profile_id', context.user.id).order('created_at',{ ascending:false }).limit(100),
    ]);
    if (subscriptionError || paymentsError || documentsError) return json({ error:'Billing information is unavailable.' }, 503);
    return json({ subscription:subscription||null,payments:payments||[],documents:documents||[] });
  }

  const admin = await isPlatformAdmin(context.supabase);
  if (!admin.ok) return json({ error:admin.error ? 'Admin authorization is unavailable.' : 'Platform administrator access required.' }, admin.error ? 503 : 403);

  if (action === 'health') {
    const config = getMorningEnvironmentConfig();
    const health = await new MorningProviderAdapter(config).verifySandboxConnectivity();
    return json({ provider:'morning', ...health });
  }

  const { data:overview, error:overviewError } = await context.supabase.rpc('platform_admin_billing_overview');
  if (overviewError) return json({ error:'Billing overview is unavailable.' }, 503);
  const { data:businesses, error:listError } = await context.supabase.rpc('platform_admin_billing_businesses',{ p_search:'',p_limit:200,p_offset:0 });
  if (listError) return json({ error:'Billing business directory is unavailable.' }, 503);
  return json({ overview:overview||{}, businesses:businesses||[] });
}

export async function POST(request) {
  const context = await authorizedContext(request);
  if (context.response) return context.response;
  const admin = await isPlatformAdmin(context.supabase);
  if (!admin.ok) return json({ error:admin.error ? 'Admin authorization is unavailable.' : 'Platform administrator access required.' }, admin.error ? 503 : 403);
  const parsed = await readMutationJson(request);
  if (parsed.error) return json({ error:'Invalid manual payment request.' }, parsed.error === 'payload-too-large' ? 413 : 400);
  const body = parsed.body;
  if (!body || typeof body.profileId !== 'string' || !/^[-0-9a-f]{36}$/i.test(body.profileId)
      || !Number.isInteger(body.amountMinor) || body.amountMinor < 0
      || body.currency !== 'ILS' || typeof body.period !== 'string' || !/^\d{4}-\d{2}$/.test(body.period)
      || typeof body.note !== 'string' || body.note.trim().length < 3 || body.note.length > 1000) {
    return json({ error:'Invalid manual payment correction.' }, 400);
  }
  const { data:correctionId, error } = await context.supabase.rpc('platform_admin_record_manual_payment',{ p_profile_id:body.profileId,p_amount_minor:body.amountMinor,p_currency:body.currency,p_billing_period:body.period,p_note:body.note.trim() });
  if (error) return json({ error:'Manual payment correction was not recorded.' }, error.code === '42501' ? 403 : 400);
  return json({ correctionId,status:'recorded' }, 201);
}
