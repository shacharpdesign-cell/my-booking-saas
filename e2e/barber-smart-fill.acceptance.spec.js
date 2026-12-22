import { createHash, randomBytes } from 'node:crypto';
import { expect, test } from '@playwright/test';
import { Client } from 'pg';

const supabaseUrl = process.env.PHASE2_LOCAL_SUPABASE_URL;
const anonKey = process.env.PHASE2_LOCAL_SUPABASE_ANON_KEY;
const ownerEmail = process.env.PHASE2_LOCAL_OWNER_EMAIL;
const ownerPassword = process.env.PHASE2_LOCAL_OWNER_PASSWORD;
const ownerName = process.env.PHASE2_LOCAL_OWNER_NAME;
const ownerSlug = process.env.PHASE2_LOCAL_OWNER_SLUG;
const databaseUrl = process.env.PHASE2_LOCAL_BOOKING_DATABASE_URL;
const databaseCa = process.env.PHASE2_LOCAL_BOOKING_DATABASE_CA;
const appOrigin = 'http://127.0.0.1:3188';

async function ownerToken(request) {
  const response = await request.post(`${supabaseUrl}/auth/v1/token?grant_type=password`, {
    headers: { apikey: anonKey },
    data: { email: ownerEmail, password: ownerPassword },
  });
  expect(response.status()).toBe(200);
  return (await response.json()).access_token;
}

async function restRpc(request, token, name, data = {}) {
  const response = await request.post(`${supabaseUrl}/rest/v1/rpc/${name}`, {
    headers: { apikey: anonKey, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    data,
  });
  expect(response.status()).toBe(200);
  return response.json();
}

test('authenticated BARBER 180x1000 Smart Fill acceptance', async ({ page, request }) => {
  test.setTimeout(180000);

  const tlsUrl = new URL(databaseUrl);
  tlsUrl.searchParams.delete('sslmode');
  const db = new Client({
    connectionString: tlsUrl.toString(),
    ssl: { ca: Buffer.from(databaseCa, 'base64').toString('utf8'), rejectUnauthorized: true },
  });
  await db.connect();

  try {
    const ownerProfile = await db.query('SELECT id FROM public.profiles WHERE slug=$1',[ownerSlug]);
    expect(ownerProfile.rows.length).toBe(1);
    const ownerProfileId = ownerProfile.rows[0].id;

    const counts = await db.query(`
      SELECT
        (SELECT count(*) FROM public.customers WHERE profile_id=$1::uuid AND id::text LIKE 'd1000000-%') AS customer_count,
        (SELECT count(*) FROM public.appointments WHERE profile_id=$1::uuid AND id::text LIKE 'd1a10000-%') AS appointment_count
    `, [ownerProfileId]);
    expect(Number(counts.rows[0].customer_count)).toBe(180);
    expect(Number(counts.rows[0].appointment_count)).toBeGreaterThanOrEqual(1000);

    await db.query(`
      INSERT INTO public.smart_fill_opportunities
        (id,profile_id,opportunity_type,service_id,opportunity_date,opportunity_start,opportunity_end,opportunity_status,explanation)
      VALUES
        ('d3000001-0000-4000-8000-000000000001',$1,'cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-08','17:30','18:00','identified','BARBER Thursday hair cancellation'),
        ('d3000001-0000-4000-8000-000000000002',$1,'cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-09','11:30','12:00','identified','BARBER Friday hair cancellation'),
        ('d3000001-0000-4000-8000-000000000003',$1,'cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-10','10:30','11:00','identified','BARBER Saturday hair cancellation'),
        ('d3000001-0000-4000-8000-000000000004',$1,'cancelled_slot','b0000000-0000-4000-8000-000000000002','2026-10-11','13:30','14:00','identified','BARBER Sunday beard cancellation'),
        ('d3000001-0000-4000-8000-000000000005',$1,'cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-12','18:30','19:00','identified','BARBER Monday hair cancellation')
      ON CONFLICT(id) DO UPDATE SET opportunity_status='identified',updated_at=clock_timestamp()
    `, [ownerProfileId]);

    await db.query(`
      UPDATE public.appointments SET status='cancelled',updated_at=clock_timestamp()
      WHERE profile_id=$1::uuid AND id::text LIKE 'd1a10000-%' AND status='scheduled'
    `, [ownerProfileId]);

    const token = await ownerToken(request);
    const scenarios = [];
    for (const id of [
      'd3000001-0000-4000-8000-000000000001',
      'd3000001-0000-4000-8000-000000000002',
      'd3000001-0000-4000-8000-000000000003',
      'd3000001-0000-4000-8000-000000000004',
      'd3000001-0000-4000-8000-000000000005',
    ]) {
      const ranked = await restRpc(request, token, 'barber_smart_fill_rank_customers', { p_opportunity_id:id });
      expect(ranked.length).toBeGreaterThan(0);
      expect(ranked.length).toBeLessThanOrEqual(5);
      scenarios.push({ opportunityId:id, top:ranked[0], ranked });
    }

    await page.setViewportSize({ width: 1440, height: 900 });
    await page.goto(appOrigin);
    await page.getByLabel('כתובת אימייל').fill(ownerEmail);
    await page.getByLabel('סיסמה').fill(ownerPassword);
    await page.getByRole('button', { name: 'התחברות', exact:true }).click();
    await expect(page).toHaveURL(/\/panel$/);
    await expect(page.getByRole('heading', { name: ownerName })).toBeVisible();

    await page.screenshot({ path: `${process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR}/barber-owner-dashboard-desktop.png`, fullPage:true });

    await page.getByRole('button', { name: 'Smart Fill', exact:true }).click();
    await expect(page.getByRole('heading', { name:'Smart Fill' })).toBeVisible();
    await page.screenshot({ path: `${process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR}/barber-smart-fill-ranked-desktop.png`, fullPage:true });

    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto('/panel');
    await page.getByRole('button', { name: 'Smart Fill', exact:true }).click();
    await page.screenshot({ path: `${process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR}/barber-smart-fill-ranked-mobile.png`, fullPage:true });

    const waitlist = await restRpc(request, token, 'owner_waitlist_list', { p_status:'open', p_limit:100 });
    const waitlistRequest = waitlist.find(row => row.offer_consent===true);
    expect(waitlistRequest).toBeTruthy();

    const offerToken = randomBytes(32).toString('hex');
    const offerTokenHash = createHash('sha256').update(offerToken).digest('hex');
    const offerCreate = await restRpc(request, token, 'owner_create_availability_offer', {
      p_waitlist_request_id:waitlistRequest.request_id,
      p_opportunity_id:'d3000001-0000-4000-8000-000000000001',
      p_token_hash:offerTokenHash,
      p_service_id:'b0000000-0000-4000-8000-000000000001',
      p_session_id:null,
      p_appointment_date:'2026-10-08',
      p_appointment_start:'17:30',
      p_appointment_end:'18:00',
      p_expires_at:'2027-01-15T00:00:00+02:00',
    });
    expect(offerCreate).toBeTruthy();

    await page.goto(`${appOrigin}/offer/#${offerToken}`);
    await expect(page.getByRole('heading', { name:ownerName })).toBeVisible();
    await page.screenshot({ path: `${process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR}/barber-offer-preview-desktop.png`, fullPage:true });

    const acceptResponse = await request.post(`${appOrigin}/api/growth/offers`, {
      data: { action:'accept', token:offerToken },
    });
    expect([200,409].includes(acceptResponse.status())).toBe(true);

    await page.goto(`${appOrigin}/${encodeURIComponent(ownerSlug)}`);
    await expect(page.getByText(ownerName, { exact:false }).first()).toBeVisible();
    await page.goto('/panel');
    await page.screenshot({ path: `${process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR}/barber-refilled-calendar-desktop.png`, fullPage:true });

    const accepted = await db.query(`
      SELECT count(*) AS accepted_count
      FROM public.availability_offers
      WHERE profile_id=$1::uuid AND status='accepted' AND accepted_appointment_id IS NOT NULL
    `, [ownerProfileId]);

    console.log(JSON.stringify({
      counts:{customers:180,appointments:Number(counts.rows[0].appointment_count)},
      scenarios:scenarios.map((scenario,index)=>({
        cancelledDate:['2026-10-08','2026-10-09','2026-10-10','2026-10-11','2026-10-12'][index],
        topCustomer:scenario.top.customer_id,
        score:Number(scenario.top.ranking_score),
        breakdown:{
          weekday:Number(scenario.top.preferred_weekday_score),hour:Number(scenario.top.preferred_hour_score),
          service:Number(scenario.top.service_preference_score),interval:Number(scenario.top.average_interval_score),
          nextVisit:Number(scenario.top.next_visit_score),recency:Number(scenario.top.recency_score),
          frequency:Number(scenario.top.frequency_score),cancellation:Number(scenario.top.cancellation_score),
          noShow:Number(scenario.top.no_show_score),waitlist:Number(scenario.top.waitlist_score),
          consent:Number(scenario.top.communication_consent_score),
        },
        explanation:scenario.top.explanation_he,
      })),
      acceptedAppointments:Number(accepted.rows[0].accepted_count),
    }, null, 2));
  } finally {
    await db.end();
  }
});
