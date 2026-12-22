import { createHmac, randomBytes, createHash } from 'node:crypto';
import { parsePhoneNumberFromString } from 'libphonenumber-js/max';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { getTrustedClientIp } from '../../../../lib/trustedClientIp.mjs';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function json(body, status = 200) {
  return Response.json(body, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
  });
}

export async function POST(request) {
  if (process.env.PILOT_MAINTENANCE_MODE === 'true') {
    return json({ error: 'Registration is temporarily unavailable.' }, 503);
  }

  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'Invalid registration request.' }, 400);
  const body = parsed.body;
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return json({ error: 'Invalid registration request.' }, 400);
  }

  const slug = typeof body.slug === 'string' ? body.slug.toLowerCase().trim() : '';
  const sessionId = typeof body.sessionId === 'string' ? body.sessionId : '';
  const customerName = typeof body.customerName === 'string' ? body.customerName.trim() : '';
  const rawPhone = typeof body.phone === 'string' ? body.phone.trim() : '';
  if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug)
      || !uuidPattern.test(sessionId)
      || !customerName
      || customerName.length > 80) {
    return json({ error: 'בדקו את פרטי ההרשמה ונסו שוב.' }, 400);
  }

  const clientAddress = getTrustedClientIp(request.headers, process.env.VERCEL === '1');
  const rateLimitSecret = process.env.BOOKING_RATE_LIMIT_SECRET;
  if (!clientAddress || !rateLimitSecret || Buffer.byteLength(rateLimitSecret) < 32) {
    return json({ error: 'שירות ההרשמה אינו מוגדר כראוי.' }, 503);
  }

  try {
    const bucketHash = createHmac('sha256', rateLimitSecret)
      .update(`${slug}:${clientAddress}`)
      .digest('hex');
    const rateLimit = await queryBookingDatabase(
      'SELECT public.consume_booking_rate_limit($1) AS result_code',
      [bucketHash],
    );
    const rateCode = rateLimit.rows[0]?.result_code;
    if (rateCode === 'PILOT_CLOSED') return json({ error: 'Registration is temporarily unavailable.' }, 503);
    if (rateCode === 'RATE_LIMITED') {
      return Response.json({ error: 'נסו שוב בעוד דקה.' }, {
        status: 429,
        headers: { 'Cache-Control': 'no-store', 'Retry-After': '60', 'Referrer-Policy': 'no-referrer' },
      });
    }
    if (rateCode !== 'ALLOWED') throw new Error('Trainer booking rate limiter failed closed.');
  } catch {
    return json({ error: 'שירות ההרשמה אינו זמין כרגע.' }, 503);
  }

  const parsedPhone = parsePhoneNumberFromString(rawPhone, 'IL');
  if (!parsedPhone || !parsedPhone.isValid() || parsedPhone.country !== 'IL' || parsedPhone.getType() !== 'MOBILE') {
    return json({ error: 'יש להזין מספר נייד ישראלי תקין.' }, 400);
  }

  const token = randomBytes(32).toString('hex');
  const tokenHash = createHash('sha256').update(token).digest('hex');
  try {
    const result = await queryBookingDatabase(
      'SELECT public.trainer_book_session($1, $2::uuid, $3, $4, $5) AS result_code',
      [slug, sessionId, customerName, parsedPhone.number, tokenHash],
    );
    const resultCode = result.rows[0]?.result_code || 'INTERNAL_ERROR';
    const status = resultCode === 'BOOKED' ? 201
      : ['SESSION_FULL', 'ALREADY_REGISTERED', 'SESSION_CONFLICT'].includes(resultCode) ? 409
        : resultCode === 'SESSION_UNAVAILABLE' ? 404
          : resultCode === 'INVALID_INPUT' ? 400 : 503;
    return json({
      resultCode,
      ...(resultCode === 'BOOKED' ? { managementToken: token } : {}),
    }, status);
  } catch {
    return json({ error: 'לא ניתן להשלים את ההרשמה כרגע. נסו שוב.' }, 503);
  }
}