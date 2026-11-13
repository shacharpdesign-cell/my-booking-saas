import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
  });
}

export async function POST(request) {
  if (process.env.PILOT_MAINTENANCE_MODE === 'true') {
    return json({ error: 'Registration management is temporarily unavailable.' }, 503);
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'קישור הניהול אינו תקין.' }, 400);
  }

  const token = typeof body.token === 'string' ? body.token : '';
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (!/^[0-9a-f]{64}$/.test(token) || reason.length > 500) {
    return json({ error: 'לא ניתן למצוא את קישור הביטול.' }, 404);
  }

  const tokenHash = createHash('sha256').update(token).digest('hex');
  try {
    const result = await queryBookingDatabase(
      'SELECT public.trainer_cancel_registration($1, $2) AS result_code',
      [tokenHash, reason || null],
    );
    const resultCode = result.rows[0]?.result_code || 'CANCELLATION_UNAVAILABLE';
    if (resultCode === 'CANCELLED') return json({ resultCode });
    if (resultCode === 'CANCELLATION_UNAVAILABLE') return json({ error: 'לא ניתן לבטל את ההרשמה דרך הקישור הזה.' }, 404);
    return json({ error: 'לא ניתן לבטל את ההרשמה כרגע.' }, 503);
  } catch {
    return json({ error: 'שירות ניהול ההרשמה אינו זמין כרגע.' }, 503);
  }
}