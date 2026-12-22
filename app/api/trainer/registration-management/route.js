import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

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

  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'קישור הניהול אינו תקין.' }, 400);
  const body = parsed.body;
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return json({ error: 'קישור הניהול אינו תקין.' }, 400);
  }

  const action = typeof body.action === 'string' ? body.action : 'cancel';
  const token = typeof body.token === 'string' ? body.token : '';
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (!/^[0-9a-f]{64}$/.test(token) || reason.length > 500) {
    return json({ error: 'לא ניתן למצוא את קישור הביטול.' }, 404);
  }

  const tokenHash = createHash('sha256').update(token).digest('hex');
  try {
    if (action === 'details') {
      const details = await queryBookingDatabase(
        'SELECT * FROM public.trainer_customer_registration_details($1)',
        [tokenHash],
      );
      const alternatives = await queryBookingDatabase(
        'SELECT * FROM public.trainer_customer_reschedule_alternatives($1)',
        [tokenHash],
      );
      if (!details.rows.length) return json({ error: 'לא ניתן למצוא את ההרשמה דרך הקישור הזה.' }, 404);
      return json({ registration: details.rows[0], alternatives: alternatives.rows });
    }

    if (action === 'reschedule') {
      const sessionId = typeof body.sessionId === 'string' ? body.sessionId : '';
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(sessionId)) {
        return json({ error: 'לא ניתן לזהות את המפגש החלופי.' }, 400);
      }
      const result = await queryBookingDatabase(
        'SELECT public.trainer_customer_reschedule_registration($1, $2::uuid) AS result_code',
        [tokenHash, sessionId],
      );
      const resultCode = result.rows[0]?.result_code || 'RESCHEDULE_UNAVAILABLE';
      if (resultCode === 'RESCHEDULED') return json({ resultCode });
      if (resultCode === 'SESSION_FULL') return json({ error: 'המפגש הזה מלא.', resultCode }, 409);
      if (resultCode === 'SESSION_UNAVAILABLE') return json({ error: 'המפגש אינו זמין.', resultCode }, 404);
      return json({ error: 'לא ניתן לשנות את ההרשמה כרגע.', resultCode }, 503);
    }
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