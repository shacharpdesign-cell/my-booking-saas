import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../lib/bookingDatabase';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, {
    status,
    headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' },
  });
}

export async function POST(request) {
  if (process.env.PILOT_MAINTENANCE_MODE === 'true') {
    return json({ error: 'Appointment management is temporarily unavailable.' }, 503);
  }
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'קישור הניהול אינו תקין.' }, 400);
  }

  const token = typeof body.token === 'string' ? body.token : '';
  const action = body.action;
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (!/^[0-9a-f]{64}$/.test(token) || !['lookup', 'cancel'].includes(action) || reason.length > 500) {
    return json({ error: 'קישור הניהול אינו תקין או שפג תוקפו.' }, 404);
  }

  const tokenHash = createHash('sha256').update(token).digest('hex');
  try {
    if (action === 'lookup') {
      const result = await queryBookingDatabase(
        'SELECT * FROM public.customer_appointment_management($1)',
        [tokenHash],
      );
      if (!result.rows[0]) return json({ error: 'לא ניתן למצוא את פרטי התור.' }, 404);
      return json(result.rows[0]);
    }

    const result = await queryBookingDatabase(
      'SELECT public.customer_cancel_appointment($1, $2) AS result_code',
      [tokenHash, reason || null],
    );
    const resultCode = result.rows[0]?.result_code || 'CANCELLATION_UNAVAILABLE';
    if (resultCode === 'CANCELLED') return json({ resultCode });
    if (resultCode === 'CANCELLATION_WINDOW_CLOSED') return json({ resultCode }, 409);
    if (resultCode === 'CANCELLATION_UNAVAILABLE') return json({ error: 'לא ניתן לבטל את התור דרך הקישור הזה.' }, 404);
    return json({ error: 'לא ניתן לבטל את התור כרגע.' }, 503);
  } catch {
    return json({ error: 'שירות ניהול התורים אינו זמין כרגע.' }, 503);
  }
}
