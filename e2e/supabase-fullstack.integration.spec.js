import { expect, test } from '@playwright/test';
import { createHash, randomBytes } from 'node:crypto';
import { Client } from 'pg';

const supabaseUrl = process.env.PHASE2_LOCAL_SUPABASE_URL;
const anonKey = process.env.PHASE2_LOCAL_SUPABASE_ANON_KEY;
const serviceRoleKey = process.env.PHASE2_LOCAL_SUPABASE_SERVICE_ROLE_KEY;
const adminEmail = process.env.PHASE2_LOCAL_ADMIN_EMAIL;
const adminPassword = process.env.PHASE2_LOCAL_ADMIN_PASSWORD;
const crossTenantUserId = process.env.PHASE2_LOCAL_CROSS_TENANT_USER_ID;
const ownerEmail = process.env.PHASE2_LOCAL_OWNER_EMAIL;
const ownerPassword = process.env.PHASE2_LOCAL_OWNER_PASSWORD;
const ownerName = process.env.PHASE2_LOCAL_OWNER_NAME;
const ownerSlug = process.env.PHASE2_LOCAL_OWNER_SLUG;
const databaseUrl = process.env.PHASE2_LOCAL_BOOKING_DATABASE_URL;
const databaseCa = process.env.PHASE2_LOCAL_BOOKING_DATABASE_CA;

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const appOrigin = 'http://127.0.0.1:3188';
const mailpitUrl = 'http://127.0.0.1:55424';

function authHeaders(token = anonKey) {
  return {
    apikey: anonKey,
    Authorization: `Bearer ${token}`,
  };
}

async function findAuthUser(request, email) {
  const response = await request.get(`${supabaseUrl}/auth/v1/admin/users?page=1&per_page=200`, {
    headers: authHeaders(serviceRoleKey),
  });
  expect(response.status()).toBe(200);
  const body = await response.json();
  const user = body.users?.find(candidate => candidate.email?.toLowerCase() === email.toLowerCase());
  expect(user?.id).toMatch(uuidPattern);
  return user;
}

async function getOwnerToken(page) {
  const token = await page.evaluate(() => {
    const key = Object.keys(window.localStorage).find(name => name.endsWith('-auth-token'));
    if (!key) return null;
    try {
      const session = JSON.parse(window.localStorage.getItem(key) || 'null');
      return session?.access_token || session?.currentSession?.access_token || null;
    } catch {
      return null;
    }
  });
  expect(typeof token).toBe('string');
  expect(token.length).toBeGreaterThan(20);
  return token;
}

async function getConfirmationUrl(request, email) {
  const deadline = Date.now() + 30_000;
  while (Date.now() < deadline) {
    const listResponse = await request.get(`${mailpitUrl}/api/v1/messages`);
    if (listResponse.status() === 200) {
      const { messages = [] } = await listResponse.json();
      const message = messages.find(item => JSON.stringify(item).toLowerCase().includes(email.toLowerCase()));
      const id = message?.ID || message?.id;
      if (id) {
        const detailResponse = await request.get(`${mailpitUrl}/api/v1/message/${encodeURIComponent(id)}`);
        if (detailResponse.status() === 200) {
          const detail = await detailResponse.json();
          const content = [detail.Text, detail.HTML, detail.text, detail.html]
            .filter(value => typeof value === 'string').join('\n')
            .replace(/&amp;/gi, '&')
            .replace(/&#x3d;/gi, '=')
            .replace(/&quot;/gi, '"');
          const candidate = content.match(/https?:\/\/127\.0\.0\.1:55421\/auth\/v1\/verify\?[^\s<>"']+/)?.[0]
            ?.replace(/[),.;]+$/, '');
          if (candidate) {
            const url = new URL(candidate);
            expect(url.origin).toBe(supabaseUrl);
            expect(url.pathname).toBe('/auth/v1/verify');
            expect(url.searchParams.get('type')).toBe('signup');
            return candidate;
          }
        }
      }
    }
    await new Promise(resolve => setTimeout(resolve, 500));
  }
  throw new Error('Local email confirmation was not delivered to Mailpit.');
}

async function signIn(request, email, password) {
  const response = await request.post(`${supabaseUrl}/auth/v1/token?grant_type=password`, {
    headers: { apikey: anonKey },
    data: { email, password },
  });
  expect(response.status()).toBe(200);
  return (await response.json()).access_token;
}

async function readProfile(request, id, token = serviceRoleKey) {
  const response = await request.get(
    `${supabaseUrl}/rest/v1/profiles?select=id,business_name,slug,business_type,business_status,weekly_hours&id=eq.${id}`,
    { headers: authHeaders(token) },
  );
  expect(response.status()).toBe(200);
  const rows = await response.json();
  return rows[0] || null;
}

test('real Supabase Auth, owner RLS/settings, public booking, cancellation, and platform-admin authorization', async ({ page, request }) => {
  test.setTimeout(180_000);

  const tlsClient = new Client({
    connectionString: (() => {
      const url = new URL(databaseUrl);
      url.searchParams.delete('sslmode');
      return url.toString();
    })(),
    ssl: { ca: Buffer.from(databaseCa, 'base64').toString('utf8'), rejectUnauthorized: true },
  });
  await tlsClient.connect();
  try {
    const identity = await tlsClient.query(`
      SELECT current_user,
             ssl.ssl AS tls_enabled,
             ssl.version AS tls_version,
             ssl.cipher AS tls_cipher
      FROM pg_catalog.pg_stat_ssl AS ssl
      WHERE ssl.pid = pg_catalog.pg_backend_pid()
    `);
    expect(identity.rows[0]).toMatchObject({ current_user: 'booking_api', tls_enabled: true });
    expect(identity.rows[0].tls_version).toMatch(/^TLSv1\.[23]$/);
  } finally {
    await tlsClient.end();
  }

  await page.goto(appOrigin);
  await page.getByRole('button', { name: 'פתיחת עסק חדש' }).click();
  await page.getByLabel('שם העסק').fill(ownerName);
  await page.getByLabel('כתובת לעמוד העסק').fill(ownerSlug);
  await page.getByLabel('כתובת אימייל').fill(ownerEmail);
  await page.getByLabel('סיסמה').fill(ownerPassword);
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('לאמת את הדוא״ל');

  const pendingOwner = await findAuthUser(request, ownerEmail);
  expect(pendingOwner.email_confirmed_at).toBeFalsy();
  const profileBeforeConfirmation = await readProfile(request, pendingOwner.id);
  expect(profileBeforeConfirmation).toBeNull();

  const confirmationUrl = await getConfirmationUrl(request, ownerEmail);
  await page.goto(confirmationUrl);
  await page.waitForFunction(origin => window.location.origin === origin, appOrigin);
  await page.getByLabel('כתובת אימייל').fill(ownerEmail);
  await page.getByLabel('סיסמה').fill(ownerPassword);
  await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  await expect(page).toHaveURL(/\/panel$/);
  await expect(page.getByRole('heading', { name: ownerName })).toBeVisible();
  await page.screenshot({ path: 'test-results/growth-dashboard-barber.png', fullPage: true });
  await page.getByRole('button', { name: 'Smart Fill', exact: true }).click();
  await page.screenshot({ path: 'test-results/growth-smart-fill-recommendations.png', fullPage: true });

  const owner = await findAuthUser(request, ownerEmail);
  expect(owner.email_confirmed_at).toBeTruthy();
  const ownerToken = await getOwnerToken(page);
  const ownerHeaders = authHeaders(ownerToken);

  const createdProfile = await readProfile(request, owner.id);
  expect(createdProfile).toMatchObject({
    id: owner.id,
    business_name: ownerName,
    slug: ownerSlug,
    business_type: 'barber',
  });

  const crossTenantRead = await request.get(
    `${supabaseUrl}/rest/v1/profiles?select=id&id=eq.${crossTenantUserId}`,
    { headers: ownerHeaders },
  );
  expect(crossTenantRead.status()).toBe(200);
  expect(await crossTenantRead.json()).toEqual([]);

  const crossTenantUpdate = await request.patch(
    `${supabaseUrl}/rest/v1/profiles?id=eq.${crossTenantUserId}`,
    {
      headers: { ...ownerHeaders, 'Content-Type': 'application/json', Prefer: 'return=representation' },
      data: { business_name: 'UNAUTHORIZED CROSS TENANT CHANGE' },
    },
  );
  expect(crossTenantUpdate.status()).toBe(200);
  expect(await crossTenantUpdate.json()).toEqual([]);
  expect((await readProfile(request, crossTenantUserId)).business_name).toBe('SYNTHETIC CROSS TENANT');

  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/panel');
  await page.getByRole('button', { name: 'רשימת המתנה', exact: true }).click();
  await page.screenshot({ path: 'test-results/waitlist-owner-mobile.png', fullPage: true });

  const targetDate = new Date();
  targetDate.setUTCHours(12, 0, 0, 0);
  const dateParts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Jerusalem',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(targetDate);
  const todayInJerusalem = `${dateParts.find(part => part.type === 'year').value}-${dateParts.find(part => part.type === 'month').value}-${dateParts.find(part => part.type === 'day').value}`;
  const localDate = new Date(`${todayInJerusalem}T12:00:00Z`);
  const daysUntilWednesday = (3 - localDate.getUTCDay() + 7) % 7 || 7;
  localDate.setUTCDate(localDate.getUTCDate() + daysUntilWednesday);
  const bookingDate = localDate.toISOString().slice(0, 10);

  const adminToken = await signIn(request, adminEmail, adminPassword);
  const anonymousAdminList = await request.get('/api/admin/businesses');
  expect(anonymousAdminList.status()).toBe(401);
  const ownerAdminList = await request.get('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${ownerToken}` },
  });
  expect(ownerAdminList.status()).toBe(403);
  const adminList = await request.get('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${adminToken}` },
  });
  expect(adminList.status()).toBe(200);

  const activation = await request.patch('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${adminToken}` },
    data: { businessId: owner.id, businessStatus: 'active' },
  });
  expect(activation.status()).toBe(200);
  expect(await activation.json()).toMatchObject({ businessId: owner.id, businessStatus: 'active' });

  const blockedAdminRpc = await request.post(
    `${supabaseUrl}/rest/v1/rpc/platform_admin_set_business_status`,
    {
      headers: ownerHeaders,
      data: { p_profile_id: owner.id, p_business_status: 'suspended' },
    },
  );
  expect([401, 403].includes(blockedAdminRpc.status())).toBe(true);
  expect((await readProfile(request, owner.id)).business_status).toBe('active');

  await page.getByRole('button', { name: 'שירותים', exact: true }).click();
  const serviceName = `Local E2E ${ownerSlug}`;
  await page.getByLabel('שם השירות').fill(serviceName);
  await page.getByLabel('משך בדקות').fill('30');
  await page.getByLabel(/מחיר בש״ח/).fill('150');
  const serviceInsertPromise = page.waitForResponse(response =>
    response.request().method() === 'POST'
    && new URL(response.url()).pathname === '/rest/v1/services',
  );
  await page.getByRole('button', { name: 'הוספת שירות', exact: true }).click();
  const serviceInsert = await serviceInsertPromise;
  if (!serviceInsert.ok()) {
    const failure = await serviceInsert.json();
    throw new Error(
      `Owner service insert failed (${serviceInsert.status()}): ${failure.code || 'unknown'} ${failure.message || ''}`,
    );
  }
  await expect(page.getByRole('status')).toContainText('השירות נוסף.');

  const servicesResponse = await request.get(
    `${supabaseUrl}/rest/v1/services?select=id,name,profile_id,is_active&profile_id=eq.${owner.id}&name=eq.${encodeURIComponent(serviceName)}`,
    { headers: ownerHeaders },
  );
  expect(servicesResponse.status()).toBe(200);
  const [service] = await servicesResponse.json();
  expect(service).toMatchObject({ name: serviceName, profile_id: owner.id, is_active: true });

  await page.getByRole('button', { name: 'העסק שלי', exact: true }).click();
  const wednesdayToggle = page.getByLabel('רביעי', { exact: true });
  if (!(await wednesdayToggle.isChecked())) await wednesdayToggle.check();
  await page.getByLabel('רביעי: שעת פתיחה').fill('10:00');
  await page.getByLabel('רביעי: שעת סגירה').fill('11:00');
  await page.getByRole('button', { name: 'שמור שעות פעילות', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('שעות הפעילות נשמרו.');
  await expect(page.getByTestId('whatsapp-connection')).toBeVisible();
  await page.screenshot({ path:'test-results/meta-whatsapp-owner-settings-desktop.png', fullPage:true });

  const persistedProfile = await readProfile(request, owner.id, ownerToken);
  expect(persistedProfile.weekly_hours['3']).toMatchObject({
    is_open: true,
    start: '10:00',
    end: '11:00',
  });

  const availability = await request.post(
    `${supabaseUrl}/rest/v1/rpc/public_available_slots`,
    {
      headers: { apikey: anonKey, Authorization: `Bearer ${anonKey}` },
      data: { p_slug: ownerSlug, p_service_id: service.id, p_local_date: bookingDate },
    },
  );
  expect(availability.status()).toBe(200);
  expect(await availability.json()).toContainEqual(expect.objectContaining({ local_label: '10:00' }));

  await page.goto(`${appOrigin}/${encodeURIComponent(ownerSlug)}`);
  await expect(page.getByText(ownerName, { exact: false }).first()).toBeVisible();
  await expect(page.getByText(serviceName, { exact: true })).toBeVisible();
  await page.getByRole('button', { name: serviceName }).click();

  const waitlistDateTarget = new Date(`${todayInJerusalem}T12:00:00Z`);
  waitlistDateTarget.setUTCDate(waitlistDateTarget.getUTCDate() + ((6 - waitlistDateTarget.getUTCDay() + 7) % 7 || 7));
  const waitlistDate = waitlistDateTarget.toISOString().slice(0, 10);
  await page.getByLabel('תאריך').fill(waitlistDate);
  await expect(page.getByText(/אין שעות פנויות|העסק סגור/)).toBeVisible({ timeout: 20_000 });
  await page.getByLabel('שם מלא').fill('WAITLIST BROWSER CUSTOMER');
  await page.getByLabel('טלפון נייד').fill('+972500000051');
  await page.getByText('אני מאשר/ת לעסק ליצור קשר בנושא בקשת ההזמנה. ללא קביעת תור אוטומטית.', { exact: true }).click();
  await page.getByText('אני מאשר/ת לקבל הצעות זמינות מפורשות עבור תורים מתאימים שהתפנו.', { exact: true }).click();
  await page.getByRole('button', { name: 'שליחת בקשת הזמנה', exact: true }).click();
  await expect(page.getByText('בקשת ההזמנה נשמרה', { exact: false })).toBeVisible({ timeout: 10_000 });

  await page.goto('/panel');
  await page.getByRole('button', { name: 'רשימת המתנה', exact: true }).click();
  await expect(page.getByText('WAITLIST BROWSER CUSTOMER')).toBeVisible();

  const waitlistList = await request.post(`${supabaseUrl}/rest/v1/rpc/owner_waitlist_list`, {
    headers: ownerHeaders,
    data: { p_status: 'open', p_limit: 100 },
  });
  expect(waitlistList.status()).toBe(200);
  const waitlistRows = await waitlistList.json();
  const waitlistRequest = waitlistRows.find(row => row.customer_name === 'WAITLIST BROWSER CUSTOMER');
  expect(waitlistRequest).toBeTruthy();
  expect(waitlistRequest.offer_consent).toBe(true);

  const opportunityGenerate = await request.post(`${supabaseUrl}/rest/v1/rpc/growth_owner_generate_opportunities`, {
    headers: ownerHeaders,
    data: { p_from: bookingDate, p_through: bookingDate },
  });
  expect(opportunityGenerate.status()).toBe(200);
  const opportunities = await request.post(`${supabaseUrl}/rest/v1/rpc/growth_owner_list_opportunities`, { headers: ownerHeaders, data:{} });
  expect(opportunities.status()).toBe(200);
  const opportunityRows = await opportunities.json();
  const opportunity = opportunityRows.find(row => row.service_id);
  if (opportunity?.opportunity_id) {
    const offerToken = randomBytes(32).toString('hex');
    const offerTokenHash = createHash('sha256').update(offerToken).digest('hex');
    const offerCreate = await request.post(`${supabaseUrl}/rest/v1/rpc/owner_create_availability_offer`, {
      headers: ownerHeaders,
      data: { p_waitlist_request_id:waitlistRequest.request_id, p_opportunity_id:opportunity.opportunity_id, p_token_hash:offerTokenHash, p_service_id:service.id, p_session_id:null, p_appointment_date:bookingDate, p_appointment_start:'10:00', p_appointment_end:'10:30', p_expires_at:'2027-01-15T00:00:00+02:00' },
    });
    expect(offerCreate.status()).toBe(200);
    await page.goto(`/offer/#${offerToken}`);
    await expect(page.getByRole('heading', { name: ownerName })).toBeVisible();
    await page.getByRole('button', { name: 'אישור ההצעה וההזמנה', exact:true }).click();
  }

  await page.goto(`${appOrigin}/${encodeURIComponent(ownerSlug)}`);
  await expect(page.getByText(ownerName, { exact: false }).first()).toBeVisible();
  await expect(page.getByText(serviceName, { exact: true })).toBeVisible();
  await page.getByRole('button', { name: serviceName }).click();
  await page.getByLabel('תאריך').fill(bookingDate);
  await expect(page.getByRole('button', { name: '10:30', exact: true })).toBeVisible({ timeout: 10_000 });
  await expect(page.getByRole('button', { name: '10:00', exact: true })).not.toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: '10:30', exact: true }).click();
  await page.getByLabel('שם מלא').fill('Synthetic local full-stack customer');
  await page.getByLabel('טלפון נייד').fill('0503456789');
  const bookingResponsePromise = page.waitForResponse(response =>
    response.request().method() === 'POST'
    && new URL(response.url()).pathname === '/api/bookings',
  );
  await page.getByRole('button', { name: 'קביעת תור', exact: true }).click();
  const booking = await bookingResponsePromise;
  expect(booking.status()).toBe(201);
  const bookingBody = await booking.json();
  expect(bookingBody.resultCode).toBe('BOOKED');
  expect(bookingBody.managementToken).toMatch(/^[0-9a-f]{64}$/);
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();

  await page.goto(`${appOrigin}/manage/#${bookingBody.managementToken}`);
  await expect(page.getByRole('heading', { name: 'פרטי התור שלך' })).toBeVisible();
  await page.getByRole('button', { name: 'ביטול התור', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('התור בוטל.');
  const cancellationReplay = await request.post('/api/booking-management', {
    data: { token: bookingBody.managementToken, action: 'cancel' },
  });
  expect(cancellationReplay.status()).toBe(404);

  const mismatchInvite = await request.post('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${adminToken}` },
    data: {
      ownerEmail: `unrelated-${ownerSlug}@example.test`,
      ownerUserId: crossTenantUserId,
      businessName: 'Synthetic mismatch recovery',
      slug: `mismatch-${ownerSlug}`,
      businessType: 'barber',
    },
  });
  expect(mismatchInvite.status()).toBe(409);

  const invitedBusiness = await request.post('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${adminToken}` },
    data: {
      ownerEmail: `invited-${ownerSlug}@example.test`,
      businessName: 'Synthetic admin-created business',
      slug: `admin-${ownerSlug}`,
      businessType: 'trainer',
    },
  });
  expect(invitedBusiness.status()).toBe(201);
  expect(await invitedBusiness.json()).toMatchObject({
    invitationSent: true,
    businessStatus: 'suspended',
  });

  const trainerEmail = `trainer-${ownerSlug}@example.test`;
  const trainerPassword = 'trainer-local-password-123';
  const trainerName = 'Synthetic Fitness Studio';
  const trainerSlug = `fitness-${ownerSlug}`;

  await page.evaluate(() => window.localStorage.clear());
  await page.goto(appOrigin);
  await page.getByRole('button', { name: 'פתיחת עסק חדש' }).click();
  await page.getByLabel('שם העסק').fill(trainerName);
  await page.getByLabel('כתובת לעמוד העסק').fill(trainerSlug);
  await page.getByLabel('סוג העסק').selectOption('trainer');
  await page.getByLabel('כתובת אימייל').fill(trainerEmail);
  await page.getByLabel('סיסמה').fill(trainerPassword);
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('לאמת את הדוא״ל');

  const trainer = await findAuthUser(request, trainerEmail);
  const trainerConfirmation = await getConfirmationUrl(request, trainerEmail);
  await page.goto(trainerConfirmation);
  await page.waitForFunction(origin => window.location.origin === origin, appOrigin);
  await page.getByLabel('כתובת אימייל').fill(trainerEmail);
  await page.getByLabel('סיסמה').fill(trainerPassword);
  await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  await expect(page).toHaveURL(/\/panel$/);
  await expect(page.getByRole('heading', { name: trainerName })).toBeVisible();

  const trainerActivation = await request.patch('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${adminToken}` },
    data: { businessId: trainer.id, businessStatus: 'active' },
  });
  expect(trainerActivation.status()).toBe(200);
  const trainerToken = await getOwnerToken(page);
  const trainerHeaders = authHeaders(trainerToken);
  const weeklyHours = {};
  for (let day = 0; day <= 6; day += 1) {
    weeklyHours[String(day)] = { is_open: true, start: '07:00', end: '22:00' };
  }
  const trainerHours = await request.patch(`${supabaseUrl}/rest/v1/profiles?id=eq.${trainer.id}`, {
    headers: { ...trainerHeaders, 'Content-Type': 'application/json', Prefer: 'return=representation' },
    data: { weekly_hours: weeklyHours },
  });
  expect(trainerHours.status()).toBe(200);
  await page.reload();
  await expect(page.getByRole('heading', { name: trainerName })).toBeVisible();

  await page.getByRole('tab', { name: 'סוגי אימונים' }).click();
  async function createClass(name, description, duration, price, capacity) {
    await page.getByLabel('שם האימון').fill(name);
    await page.getByLabel('תיאור').fill(description);
    await page.getByLabel('משך בדקות').fill(String(duration));
    await page.getByLabel('מחיר ₪').fill(String(price));
    await page.getByLabel('קיבולת').fill(String(capacity));
    const createResponsePromise = page.waitForResponse(response =>
      response.request().method() === 'POST'
      && new URL(response.url()).pathname === '/rest/v1/rpc/trainer_owner_create_class_type'
    );
    await page.getByRole('button', { name: 'הוספת סוג אימון', exact: true }).click();
    const createResponse = await createResponsePromise;
    if (!createResponse.ok()) {
      throw new Error(`Create class RPC failed (${createResponse.status()}): ${await createResponse.text()}`);
    }
    await expect(page.getByText('סוג האימון נוסף.', { exact: true })).toBeVisible();
  }
  await createClass('Pilates', 'Pilates mat class', 60, 120, 8);
  await createClass('Functional Training', 'Functional strength class', 45, 150, 12);
  await createClass('Yoga', 'Group yoga class', 60, 110, 15);
  await page.screenshot({ path: 'test-results/fitness-class-types.png', fullPage: true });

  await page.getByRole('tab', { name: 'יומן' }).click();
  const future = new Date(`${todayInJerusalem}T12:00:00Z`);
  future.setUTCDate(future.getUTCDate() + 7);
  const scheduleDate = future.toISOString().slice(0, 10);

  async function createOccurrence(className, time, capacity) {
    const serviceSelect = page.getByLabel('שירות');
    const labels = await serviceSelect.locator('option').allTextContents();
    const matchingLabel = labels.find(label => label.includes(className));
    if (!matchingLabel) throw new Error(`Missing class option: ${className}`);
    await serviceSelect.selectOption({ label: matchingLabel });
    await page.getByLabel('תאריך').fill(scheduleDate);
    await page.getByLabel('שעה').fill(time);
    await page.getByLabel('מקומות').fill(String(capacity));
    await page.getByRole('button', { name: 'הוספת אימון', exact: true }).click();
    await expect(page.getByText('האימון נוסף ליומן.', { exact: true })).toBeVisible();
  }
  await createOccurrence('Pilates', '08:00', 8);
  await createOccurrence('Functional Training', '09:00', 12);
  await createOccurrence('Yoga', '11:00', 15);
  await createOccurrence('Pilates', '19:00', 6);

  await page.reload();
  await page.screenshot({ path: 'test-results/growth-dashboard-fitness.png', fullPage: true });
  await page.getByRole('tab', { name: 'יומן' }).click();
  await expect(page.getByRole('heading', { name: 'לוח אימונים' })).toBeVisible();
  await page.screenshot({ path: 'test-results/fitness-owner-weekly-timetable.png', fullPage: true });
  await page.screenshot({ path: 'test-results/fitness-occurrence-capacity-editor.png', fullPage: true });

  const ownerPilates = page.locator('button').filter({ hasText: 'Pilates' }).filter({ hasText: '08:00' }).first();
  await ownerPilates.click();
  await page.getByPlaceholder('שם משתתף').fill('Manual Pilates Participant');
  await page.getByPlaceholder('050-0000000').fill('0503456789');
  await page.getByRole('button', { name: 'הוספת משתתף', exact: true }).click();
  await expect(page.getByText('המשתתף נרשם לאימון.', { exact: true })).toBeVisible();
  await page.screenshot({ path: 'test-results/fitness-participant-management.png', fullPage: true });

  await page.getByRole('tab', { name: 'סדרות' }).click();
  await page.getByLabel('יום בשבוע').selectOption('0');
  await page.getByLabel('מתאריך').fill(scheduleDate);
  await page.getByLabel('עד תאריך').fill(scheduleDate);
  await page.getByLabel('שעה').fill('10:00');
  await page.getByRole('button', { name: 'יצירת סדרה', exact: true }).click();
  await expect(page.getByText(/הסדרה נוצרה/)).toBeVisible();
  await page.screenshot({ path: 'test-results/fitness-recurring-configuration.png', fullPage: true });

  await page.goto(`${appOrigin}/${encodeURIComponent(trainerSlug)}`);
  await expect(page.getByRole('heading', { name: trainerName })).toBeVisible();
  await expect(page.getByText('אימוני סטודיו קבוצתיים')).toBeVisible();
  await page.screenshot({ path: 'test-results/fitness-public-schedule.png', fullPage: true });

  const publicPilates = page.locator('button').filter({ hasText: 'Pilates' }).filter({ hasText: '08:00' }).first();
  await publicPilates.click();
  await page.getByLabel('שם מלא').fill('Synthetic Pilates Participant');
  await page.getByLabel('טלפון נייד').fill('0503456788');
  const publicRegistrationResponse = page.waitForResponse(response =>
    response.request().method() === 'POST'
    && new URL(response.url()).pathname === '/api/trainer/bookings'
  );
  await page.getByRole('button', { name: 'הרשמה לאימון', exact: true }).click();
  const publicRegistration = await publicRegistrationResponse;
  expect(publicRegistration.status()).toBe(201);
  const publicRegistrationBody = await publicRegistration.json();
  const publicRegistrationToken = publicRegistrationBody.managementToken;
  await expect(page.getByText('נרשמתם לאימון. שמרו את קישור ניהול ההרשמה.')).toBeVisible();
  await page.screenshot({ path: 'test-results/fitness-registration-success.png', fullPage: true });


  const publicSessions = await request.post(
    `${supabaseUrl}/rest/v1/rpc/trainer_public_sessions`,
    { headers: authHeaders(anonKey), data: { p_slug: trainerSlug, p_from: scheduleDate, p_through: scheduleDate, p_limit: 200 } },
  );
  expect(publicSessions.status()).toBe(200);
  const publicRows = await publicSessions.json();
  expect(publicRows.length).toBeGreaterThanOrEqual(4);

  const pilatesRow = publicRows.find(row => row.service_name === 'Pilates');
  const yogaRow = publicRows.find(row => row.service_name === 'Yoga');
  expect(pilatesRow).toBeTruthy();
  expect(yogaRow).toBeTruthy();
  const publicDuplicate = await request.post('/api/trainer/bookings', {
    headers: { 'x-real-ip': '198.51.100.29' },
    data: { slug: trainerSlug, sessionId: pilatesRow.session_id, customerName: 'Duplicate Pilates Participant', phone: '0503456788' },
  });
  expect(publicDuplicate.status()).toBe(409);

  const publicCancellation = await request.post('/api/trainer/registration-management', {
    data: { action: 'cancel', token: publicRegistrationToken, reason: 'Acceptance cancellation' },
  });
  expect(publicCancellation.status()).toBe(200);
  const publicCancellationReplay = await request.post('/api/trainer/registration-management', {
    data: { action: 'cancel', token: publicRegistrationToken, reason: '' },
  });
  expect(publicCancellationReplay.status()).toBe(404);

  for (let index = 0; index < 15; index += 1) {
    const phone = `050${String(3456789 + index).padStart(7, '0')}`;
    const ownerRegistration = await request.post(
      `${supabaseUrl}/rest/v1/rpc/trainer_owner_add_registration`,
      {
        headers: { ...trainerHeaders, 'Content-Type': 'application/json' },
        data: {
          p_session_id: yogaRow.session_id,
          p_customer_name: `Yoga Participant ${index + 1}`,
          p_customer_phone: phone,
        },
      },
    );
    expect(ownerRegistration.status()).toBe(200);
  }
  const yogaDuplicate = await request.post('/api/trainer/bookings', {
    headers: { 'x-real-ip': '198.51.100.33' },
    data: { slug: trainerSlug, sessionId: yogaRow.session_id, customerName: 'Duplicate Yoga Participant', phone: '0503456789' },
  });
  expect(yogaDuplicate.status()).toBe(409);

  await page.reload();
  await expect(page.getByText(/מלא/).first()).toBeVisible();
  await page.screenshot({ path: 'test-results/fitness-fully-booked-state.png', fullPage: true });

  const registrations = await request.post(
    `${supabaseUrl}/rest/v1/rpc/trainer_owner_list_registrations`,
    { headers: { ...trainerHeaders, 'Content-Type': 'application/json' }, data: { p_session_id: yogaRow.session_id } },
  );
  expect(registrations.status()).toBe(200);
  const [firstRegistration] = await registrations.json();
  expect(firstRegistration.registration_id).toMatch(uuidPattern);
  const ownerCancellation = await request.post(
    `${supabaseUrl}/rest/v1/rpc/trainer_owner_set_registration_status`,
    {
      headers: { ...trainerHeaders, 'Content-Type': 'application/json' },
      data: { p_registration_id: firstRegistration.registration_id, p_status: 'cancelled' },
    },
  );
  expect(ownerCancellation.status()).toBe(200);
  await page.reload();
  await expect(page.getByText(/מקומות פנויים/).first()).toBeVisible();

  const beautyEmail = `beauty-${ownerSlug}@example.test`;
  const beautyPassword = 'beauty-local-password-123';
  const beautyName = 'Synthetic Beauty Studio';
  const beautySlug = `beauty-${ownerSlug}`;
  await page.evaluate(() => window.localStorage.clear());
  await page.goto(appOrigin);
  await page.getByRole('button', { name: 'פתיחת עסק חדש' }).click();
  await page.getByLabel('שם העסק').fill(beautyName);
  await page.getByLabel('כתובת לעמוד העסק').fill(beautySlug);
  await page.getByLabel('סוג העסק').selectOption('beauty');
  await page.getByLabel('כתובת אימייל').fill(beautyEmail);
  await page.getByLabel('סיסמה').fill(beautyPassword);
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('לאמת את הדוא״ל');
  const beauty = await findAuthUser(request, beautyEmail);
  const beautyConfirmation = await getConfirmationUrl(request, beautyEmail);
  await page.goto(beautyConfirmation);
  await page.waitForFunction(origin => window.location.origin === origin, appOrigin);
  await page.getByLabel('כתובת אימייל').fill(beautyEmail);
  await page.getByLabel('סיסמה').fill(beautyPassword);
  await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  await expect(page).toHaveURL(/\/panel$/);
  const beautyActivation = await request.patch('/api/admin/businesses', {
    headers: { Authorization: `Bearer ${adminToken}` },
    data: { businessId: beauty.id, businessStatus: 'active' },
  });
  expect(beautyActivation.status()).toBe(200);
  await page.reload();
  await expect(page.getByText(beautyName, { exact: false }).first()).toBeVisible();
  await page.screenshot({ path: 'test-results/growth-dashboard-beauty.png', fullPage: true });

  await page.setViewportSize({ width: 390, height: 844 });
  await page.screenshot({ path: 'test-results/fitness-mobile-public-booking.png', fullPage: true });
});
