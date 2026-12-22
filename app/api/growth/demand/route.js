import { createHash, randomBytes } from 'node:crypto';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' } });
}

export async function POST(request) {
  if (process.env.PILOT_MAINTENANCE_MODE === 'true') return json({ error: 'Booking requests are temporarily unavailable.' }, 503);
  const parsed = await readMutationJson(request);
  if (parsed.error) return json({ error: 'פרטי הבקשה אינם תקינים.' }, 400);
  const body = parsed.body;
  if (!body || typeof body !== 'object' || Array.isArray(body)) return json({ error: 'פרטי הבקשה אינם תקינים.' }, 400);

  const slug = typeof body.slug === 'string' ? body.slug.trim().toLowerCase() : '';
  const customerName = typeof body.customerName === 'string' ? body.customerName.trim() : '';
  const phone = typeof body.phone === 'string' ? body.phone.trim() : '';
  const communicationPreference = ['whatsapp', 'phone', 'email'].includes(body.communicationPreference) ? body.communicationPreference : 'whatsapp';
  const consent = body.consent === true;
  const offerConsent = body.offerConsent === true;
  const dates = Array.isArray(body.preferredDates)
    ? body.preferredDates.filter(date => typeof date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(date)).slice(0, 14)
    : [];
  const serviceId = typeof body.serviceId === 'string' && /^[0-9a-f-]{36}$/i.test(body.serviceId) ? body.serviceId : null;
  const sessionId = typeof body.sessionId === 'string' && /^[0-9a-f-]{36}$/i.test(body.sessionId) ? body.sessionId : null;
  const start = typeof body.preferredStart === 'string' && /^\d{2}:\d{2}$/.test(body.preferredStart) ? body.preferredStart : null;
  const end = typeof body.preferredEnd === 'string' && /^\d{2}:\d{2}$/.test(body.preferredEnd) ? body.preferredEnd : null;

  if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || !customerName || customerName.length > 80 || !consent) {
    return json({ error: 'יש למלא שם, סלוג העסק ולאשר את השימוש בפרטים.' }, 400);
  }

  const managementToken = randomBytes(32).toString('hex');
  const tokenHash = createHash('sha256').update(managementToken).digest('hex');
  try {
    const result = await queryBookingDatabase(
      'SELECT public.growth_capture_request_with_offer_consent($1,$2::uuid,$3::uuid,$4,$5,$6::date[],$7::time,$8::time,$9,$10,$11,$12) AS request_id',
      [slug, serviceId, sessionId, customerName, phone, dates, start, end, communicationPreference, tokenHash, consent, offerConsent],
    );
    const requestId = result.rows[0]?.request_id;
    if (!requestId) return json({ resultCode: 'DUPLICATE_REQUEST' }, 409);
    return json({ resultCode: 'REQUEST_CAPTURED', managementToken }, 201);
  } catch (error) {
    console.error('waitlist_capture_failed', { code:error?.code || null, detail:error?.detail || null, where:error?.where || null });
    if (error?.code === '22023') return json({ error: 'פרטי הבקשה אינם תקינים.' }, 400);
    if (error?.code === 'P0002') return json({ error: 'השירות או הכיתה אינם זמינים.' }, 404);
    return json({ error: 'לא ניתן לשמור את בקשת ההזמנה כרגע.' }, 503);
  }
}
