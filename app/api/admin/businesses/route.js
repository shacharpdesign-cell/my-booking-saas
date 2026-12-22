import { createClient } from '@supabase/supabase-js';
import { getSupabaseAdmin } from '../../../../lib/supabaseAdmin';
import { isBusinessStatus, validateBusinessInvitation } from '../../../../lib/platformAdmin.mjs';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';
import { getMorningEnvironmentConfig, MorningProviderAdapter } from '../../../../lib/morningProvider.mjs';

export const runtime = 'nodejs';

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function json(body, status = 200) {
  return Response.json(body, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
  });
}

function getInviteRedirectUrl() {
  const configuredBaseUrl = process.env.APP_BASE_URL;
  if (!configuredBaseUrl) return null;
  try {
    const url = new URL(configuredBaseUrl);
    const localHttp = url.protocol === 'http:'
      && ['localhost', '127.0.0.1'].includes(url.hostname);
    if (url.protocol !== 'https:' && !localHttp) return null;
    return new URL('/invite', url.origin).toString();
  } catch {
    return null;
  }
}

async function getAuthorizedAdmin(request) {
  const authorization = request.headers.get('authorization') || '';
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(authorization);
  if (!match) return { response: json({ error: 'Authentication required.' }, 401) };

  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !anonKey) return { response: json({ error: 'Admin API is not configured.' }, 503) };

  const supabase = createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
    global: { headers: { Authorization: `Bearer ${match[1]}` } },
  });
  const { data: { user }, error: authError } = await supabase.auth.getUser(match[1]);
  if (authError || !user) return { response: json({ error: 'Authentication required.' }, 401) };

  const { data: isAdmin, error: authorizationError } = await supabase.rpc('platform_admin_check');
  if (authorizationError) {
    console.error('Platform admin authorization check failed', authorizationError.code || 'RPC_ERROR');
    return { response: json({ error: 'Admin authorization is unavailable.' }, 503) };
  }
  if (isAdmin !== true) return { response: json({ error: 'Platform administrator access required.' }, 403) };

  return { supabase, user };
}

export async function GET(request) {
  const context = await getAuthorizedAdmin(request);
  if (context.response) return context.response;

  const action = new URL(request.url).searchParams.get('action');
  if (action === 'billing-health') {
    const config = getMorningEnvironmentConfig();
    const health = await new MorningProviderAdapter(config).verifySandboxConnectivity();
    return json({ provider:'morning', ...health });
  }
  if (action === 'billing') {
    const { data: overview, error: overviewError } = await context.supabase.rpc('platform_admin_billing_overview');
    if (overviewError) return json({ error:'Billing overview is unavailable.' }, 503);
    const { data: businesses, error: listError } = await context.supabase.rpc('platform_admin_billing_businesses',{ p_search:'',p_limit:200,p_offset:0 });
    if (listError) return json({ error:'Billing business directory is unavailable.' }, 503);
    return json({ overview:overview||{}, businesses:businesses||[] });
  }

  const { data, error } = await context.supabase.rpc('platform_admin_list_businesses', {
    p_limit: 200,
    p_offset: 0,
  });
  if (error) {
    console.error('Platform admin business list failed', error.code || 'RPC_ERROR');
    return json({ error: 'Business list is unavailable.' }, 503);
  }
  return json({ businesses: data || [] });
}

export async function POST(request) {
  const context = await getAuthorizedAdmin(request);
  if (context.response) return context.response;

  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'Invalid business request.' }, 400);
  const body = parsed.body;

  if (body?.action === 'manual-payment') {
    if (!body.profileId || !uuidPattern.test(body.profileId)
        || !Number.isInteger(body.amountMinor) || body.amountMinor < 0
        || body.currency !== 'ILS' || !/^\d{4}-\d{2}$/.test(body.period || '')
        || typeof body.note !== 'string' || body.note.trim().length < 3 || body.note.length > 1000) {
      return json({ error:'Invalid manual payment correction.' }, 400);
    }
    const { data: correctionId, error: correctionError } = await context.supabase.rpc('platform_admin_record_manual_payment',{ p_profile_id:body.profileId,p_amount_minor:body.amountMinor,p_currency:'ILS',p_billing_period:body.period,p_note:body.note.trim() });
    if (correctionError) return json({ error:'Manual payment correction was not recorded.' }, correctionError.code === '42501' ? 403 : 400);
    return json({ correctionId,status:'recorded' }, 201);
  }

  const invitation = validateBusinessInvitation(body);
  if (!invitation) return json({ error: 'Check the owner email and business details.' }, 400);
  const recoveryOwnerId = body.ownerUserId;
  if (recoveryOwnerId !== undefined
      && (typeof recoveryOwnerId !== 'string' || !uuidPattern.test(recoveryOwnerId))) {
    return json({ error: 'Invalid invitation recovery reference.' }, 400);
  }
  const redirectTo = getInviteRedirectUrl();
  if (!redirectTo) return json({ error: 'Owner invitation redirect is not configured.' }, 503);

  let invitedOwnerId = '';
  try {
    const supabaseAdmin = getSupabaseAdmin();
    let ownerUser;
    if (recoveryOwnerId) {
      const { data: ownerData, error: ownerLookupError } = await supabaseAdmin.auth.admin.getUserById(recoveryOwnerId);
      if (ownerLookupError || !ownerData?.user
          || ownerData.user.email?.trim().toLowerCase() !== invitation.ownerEmail) {
        return json({ error: 'The existing invitation could not be verified for this email.' }, 409);
      }
      ownerUser = ownerData.user;
    } else {
      const { data: inviteData, error: inviteError } = await supabaseAdmin.auth.admin.inviteUserByEmail(
        invitation.ownerEmail,
        { redirectTo },
      );
      if (inviteError || !inviteData?.user?.id) {
        console.error('Platform admin owner invitation failed', inviteError?.code || 'INVITE_ERROR');
        return json({ error: 'Owner invitation could not be sent. For an existing or previously invited owner, provide the Auth User ID to complete setup.' }, 409);
      }
      ownerUser = inviteData.user;
    }
    invitedOwnerId = ownerUser.id;

    const { data: businessId, error: createError } = await context.supabase.rpc('platform_admin_create_business', {
      p_owner_id: ownerUser.id,
      p_business_name: invitation.businessName,
      p_slug: invitation.slug,
      p_business_type: invitation.businessType,
    });
    if (createError || !businessId) {
      console.error('Platform admin business creation failed after invitation', createError?.code || 'RPC_ERROR');
      return json({
        error: 'The invitation was sent, but business setup did not complete. Resolve the pending invite before retrying.',
        invitationSent: true,
        ownerUserId: invitedOwnerId,
      }, 502);
    }

    return json({ businessId, invitationSent: true, businessStatus: 'suspended' }, 201);
  } catch (error) {
    console.error('Platform admin invitation service failed', error?.name || 'SERVER_ERROR');
    if (invitedOwnerId) {
      return json({
        error: 'The invitation was sent, but business setup did not complete. Retry setup for the existing invite.',
        invitationSent: true,
        ownerUserId: invitedOwnerId,
      }, 502);
    }
    return json({ error: 'Owner invitation service is unavailable.' }, 503);
  }
}

export async function PATCH(request) {
  const context = await getAuthorizedAdmin(request);
  if (context.response) return context.response;

  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'Invalid business status request.' }, 400);
  const body = parsed.body;

  if (!body || typeof body !== 'object' || Array.isArray(body)
      || typeof body.businessId !== 'string'
      || !uuidPattern.test(body.businessId)
      || !isBusinessStatus(body.businessStatus)) {
    return json({ error: 'Invalid business status request.' }, 400);
  }

  const { data, error } = await context.supabase.rpc('platform_admin_set_business_status', {
    p_profile_id: body.businessId,
    p_business_status: body.businessStatus,
  });
  if (error || data !== true) {
    const status = error?.code === 'P0002' ? 404 : error?.code === '42501' ? 403 : 503;
    if (status === 503) console.error('Platform admin status update failed', error?.code || 'RPC_ERROR');
    return json({ error: status === 404 ? 'Business not found.' : 'Business status could not be updated.' }, status);
  }
  return json({ businessId: body.businessId, businessStatus: body.businessStatus });
}