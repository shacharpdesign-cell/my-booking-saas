import { createHash, randomBytes } from 'node:crypto';
import { parsePhoneNumberFromString } from 'libphonenumber-js/max';
import { getBookingDatabase } from '../../../lib/bookingDatabase';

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
  let body;
  try {
    body = await request.json();
  } catch {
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

  const parsedPhone = parsePhoneNumberFromString(rawPhone, 'IL');
  if (!parsedPhone || !parsedPhone.isValid() || parsedPhone.country !== 'IL' || parsedPhone.getType() !== 'MOBILE') {
    return json({ error: 'יש להזין מספר נייד ישראלי תקין.' }, 400);
  }

  const managementToken = randomBytes(32).toString('hex');
  const managementTokenHash = createHash('sha256').update(managementToken).digest('hex');
  try {
    const result = await getBookingDatabase().query(
      'SELECT public.booking_create($1, $2::uuid, $3::date, $4::time, $5, $6, $7) AS result_code',
      [slug, serviceId, localDate, localStart, customerName, parsedPhone.number, managementTokenHash],
    );
    const resultCode = result.rows[0]?.result_code || 'INTERNAL_ERROR';
    return json({
      resultCode,
      ...(resultCode === 'BOOKED' ? { managementToken } : {}),
    }, resultCode === 'BOOKED' ? 201 : resultCode === 'SLOT_CONFLICT' ? 409 : 400);
  } catch {
    return json({ error: 'לא ניתן להשלים את ההזמנה כרגע. נסו שוב.' }, 503);
  }
}
