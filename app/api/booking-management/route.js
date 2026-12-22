import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../lib/bookingDatabase';
import { readMutationJson } from '../../../lib/requestLimits.mjs';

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
  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'קישור הניהול אינו תקין.' }, 400);
  const body = parsed.body;
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return json({ error: 'קישור הניהול אינו תקין.' }, 400);
  }

  const token = typeof body.token === 'string' ? body.token : '';
  const action = body.action;
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (!/^[0-9a-f]{64}$/.test(token) || !['lookup', 'cancel', 'alternatives', 'reschedule', 'confirm_attendance', 'attendance_status'].includes(action) || reason.length > 500) {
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

    if (action === 'confirm_attendance') {
      const confirmation = await queryBookingDatabase(
        'SELECT public.customer_confirm_attendance($1) AS result_code',
        [tokenHash],
      );
      const resultCode = confirmation.rows[0]?.result_code || 'INVALID_TOKEN';
      if (!['CONFIRMED', 'INVALIDATED', 'EXPIRED'].includes(resultCode)) {
        return json({ error: 'קישור אישור הנוכחות אינו תקין.', resultCode }, 404);
      }
      return json({ resultCode });
    }

    if (action === 'attendance_status') {
      const statusResult = await queryBookingDatabase(
        'SELECT status, appointment_status, expires_at FROM public.customer_attendance_status($1)',
        [tokenHash],
      );
      return json(statusResult.rows[0] || { status: 'unavailable', appointment_status: null, expires_at: null });
    }

    if (action === 'alternatives') {
      const localDate = typeof body.localDate === 'string' ? body.localDate : '';
      if (!/^\d{4}-\d{2}-\d{2}$/.test(localDate)) return json({ error: 'תאריך לא תקין.' }, 400);
      const result = await queryBookingDatabase(
        'SELECT local_label FROM public.customer_reschedule_alternatives($1, $2::date)',
        [tokenHash, localDate],
      );
      return json({ alternatives: result.rows.map((row) => row.local_label) });
    }

    if (action === 'reschedule') {
      const localDate = typeof body.localDate === 'string' ? body.localDate : '';
      const localStart = typeof body.localStart === 'string' ? body.localStart : '';
      if (!/^\d{4}-\d{2}-\d{2}$/.test(localDate) || !/^([01]\d|2[0-3]):[0-5]\d$/.test(localStart)) return json({ error: 'פרטי המועד אינם תקינים.' }, 400);
      const result = await queryBookingDatabase(
        'SELECT public.customer_reschedule_appointment($1, $2::date, $3::time) AS result_code',
        [tokenHash, localDate, localStart],
      );
      const resultCode = result.rows[0]?.result_code || 'RESCHEDULE_UNAVAILABLE';
      if (resultCode === 'RESCHEDULED') return json({ resultCode });
      if (resultCode === 'SLOT_CONFLICT') return json({ resultCode }, 409);
      if (resultCode === 'RESCHEDULE_WINDOW_CLOSED') return json({ resultCode }, 409);
      return json({ resultCode, error: 'לא ניתן לשנות את המועד כרגע.' }, 409);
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
