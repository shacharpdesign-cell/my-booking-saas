import { createHash, createHmac, randomBytes } from 'node:crypto';
import { parsePhoneNumberFromString } from 'libphonenumber-js/max';
import { queryBookingDatabase } from '../../../lib/bookingDatabase';
import { getTrustedClientIp } from '../../../lib/trustedClientIp.mjs';
import { bookingResultStatus } from '../../../lib/bookingResult.mjs';
import { readMutationJson } from '../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const datePattern = /^\d{4}-\d{2}-\d{2}$/;
const timePattern = /^(?:[01]\d|2[0-3]):[0-5]\d$/;

function json(body, status = 200) {
  return Response.json(body, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
  });
}

export async function POST(request) {
  if (process.env.PILOT_MAINTENANCE_MODE === 'true') {
    return json({ error: 'Booking is temporarily unavailable.' }, 503);
  }
  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'Invalid booking request.' }, 400);
  const body = parsed.body;
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return json({ error: 'Invalid booking request.' }, 400);
  }

  const slug = typeof body.slug === 'string' ? body.slug.toLowerCase().trim() : '';
  const serviceId = typeof body.serviceId === 'string' ? body.serviceId : '';
  const localDate = typeof body.localDate === 'string' ? body.localDate : '';
  const localStart = typeof body.localStart === 'string' ? body.localStart : '';
  const customerName = typeof body.customerName === 'string' ? body.customerName.trim() : '';
  const rawPhone = typeof body.phone === 'string' ? body.phone.trim() : '';
  const date = datePattern.test(localDate) ? new Date(`${localDate}T12:00:00Z`) : null;

  if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug)
      || !uuidPattern.test(serviceId)
      || !date || Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== localDate
      || !timePattern.test(localStart)
      || !customerName
      || customerName.length > 80) {
    return json({ error: 'בדקו את פרטי ההזמנה ונסו שוב.' }, 400);
  }

  const localSupabaseUrl = process.env.PHASE2_LOCAL_SUPABASE_URL;
  const isExplicitLocalEnvironment = localSupabaseUrl === 'http://127.0.0.1:55421'
    || localSupabaseUrl === 'http://localhost:55421';
  const clientAddress = getTrustedClientIp(request.headers, process.env.VERCEL === '1')
    || (isExplicitLocalEnvironment ? '127.0.0.1' : '');
  const rateLimitSecret = process.env.BOOKING_RATE_LIMIT_SECRET;
  if (!clientAddress || !rateLimitSecret || Buffer.byteLength(rateLimitSecret) < 32) {
    return json({ error: 'שירות ההזמנות אינו מוגדר כראוי.' }, 503);
  }

  try {
    const bucketHash = createHmac('sha256', rateLimitSecret)
      .update(`${slug}:${clientAddress}`)
      .digest('hex');
    const limit = await queryBookingDatabase(
      'SELECT public.consume_booking_rate_limit($1) AS result_code',
      [bucketHash],
    );
    const rateResult = limit.rows[0]?.result_code;
    if (rateResult === 'PILOT_CLOSED') {
      return json({ error: 'Booking is temporarily unavailable.' }, 503);
    }
    if (rateResult === 'RATE_LIMITED') {
      return Response.json({ error: 'נסי שוב בעוד דקה.' }, {
        status: 429,
        headers: { 'Cache-Control': 'no-store', 'Retry-After': '60', 'Referrer-Policy': 'no-referrer' },
      });
    }
    if (rateResult !== 'ALLOWED') throw new Error('Booking rate limiter failed closed.');
  } catch (error) {
    const knownFailures = new Map([
      ['Booking database is not configured.', 'DB_URL_MISSING'],
      ['Booking database connection is invalid.', 'DB_URL_INVALID'],
      ['Booking database must use the restricted booking_api role over TLS.', 'DB_ROLE_OR_TLS_CONFIG'],
      ['Booking database connection failed role/TLS verification.', 'DB_ROLE_OR_TLS_MISMATCH'],
    ]);
    const failureClass = error?.code || error?.cause?.code
      || knownFailures.get(error?.message)
      || 'DATABASE_ERROR';
    console.error('Public booking rate-limit database failure', failureClass);
    return json({ error: 'שירות ההזמנות אינו זמין כרגע.' }, 503);
  }

  const parsedPhone = parsePhoneNumberFromString(rawPhone, 'IL');
  if (!parsedPhone || !parsedPhone.isValid() || parsedPhone.country !== 'IL' || parsedPhone.getType() !== 'MOBILE') {
    return json({ error: 'יש להזין מספר נייד ישראלי תקין.' }, 400);
  }

  const managementToken = randomBytes(32).toString('hex');
  const managementTokenHash = createHash('sha256').update(managementToken).digest('hex');
  try {
    const result = await queryBookingDatabase(
      'SELECT public.booking_create($1, $2::uuid, $3::date, $4::time, $5, $6, $7) AS result_code',
      [slug, serviceId, localDate, localStart, customerName, parsedPhone.number, managementTokenHash],
    );
    const resultCode = result.rows[0]?.result_code || 'INTERNAL_ERROR';
    const status = bookingResultStatus(resultCode);
    if (status === 503) console.error('Public booking database returned a service failure');
    return json({
      resultCode,
      ...(resultCode === 'BOOKED' ? { managementToken } : {}),
    }, status);
  } catch (error) {
    const failureClass = error?.code || error?.cause?.code
      || (error instanceof Error ? error.message : 'DATABASE_ERROR');
    console.error('Public booking database failure', failureClass);
    return json({ error: 'לא ניתן להשלים את ההזמנה כרגע. נסו שוב.' }, 503);
  }
}
