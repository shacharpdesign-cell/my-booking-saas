import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' } });
}

export async function POST(request) {
  const parsed = await readMutationJson(request);
  if (parsed.error) return json({ error: 'בקשת ההצעה אינה תקינה.' }, 400);
  const body = parsed.body;
  if (!body || typeof body !== 'object') return json({ error: 'בקשת ההצעה אינה תקינה.' }, 400);

  const action = body.action;
  const token = typeof body.token === 'string' ? body.token : '';
  if (!/^[0-9a-f]{64}$/.test(token)) return json({ error: 'קישור ההצעה אינו תקין.' }, 404);
  const tokenHash = createHash('sha256').update(token).digest('hex');

  try {
    if (action === 'withdraw-request') {
      const result = await queryBookingDatabase(
        'SELECT public.growth_public_withdraw_request($1) AS withdrawn', [tokenHash],
      );
      if (result.rows[0]?.withdrawn) return json({ resultCode: 'WITHDRAWN' });
      return json({ error: 'הבקשה כבר נסגרה או שפג תוקפה.' }, 404);
    }

    if (action === 'validate') {
      const availability = await queryBookingDatabase(
        'SELECT * FROM public.public_validate_availability_offer($1)', [tokenHash],
      );
      if (availability.rows.length) return json({ opportunity: availability.rows[0] });
      const result = await queryBookingDatabase(
        'SELECT * FROM public.growth_public_validate_offer($1)', [tokenHash],
      );
      if (!result.rows.length) return json({ error: 'ההצעה פגה או שאינה זמינה.', resultCode: 'OFFER_UNAVAILABLE' }, 404);
      return json({ opportunity: result.rows[0] });
    }

    if (action === 'accept') {
      const result = await queryBookingDatabase(
        'SELECT public.public_accept_availability_offer($1) AS result_code', [tokenHash],
      );
      const resultCode = result.rows[0]?.result_code || 'INVALID_OFFER';
      if (resultCode === 'ACCEPTED') return json({ resultCode });
      return json({ error: 'ההצעה אינה ניתנת לקבלה כרגע.', resultCode }, 409);
    }

    return json({ error: 'פעולה אינה נתמכת.' }, 400);
  } catch {
    return json({ error: 'שירות הצעות ההזמנה אינו זמין כרגע.' }, 503);
  }
}
