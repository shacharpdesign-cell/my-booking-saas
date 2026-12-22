import { expect, test } from '@playwright/test';

const APP_ORIGIN = 'http://127.0.0.1:3188';
const OWNER_ID = '8d000000-0000-4000-8000-000000000001';
const OTHER_OWNER_ID = '8d000000-0000-4000-8000-000000000002';
const SERVICE_STRENGTH_ID = '8d000000-0000-4000-8000-000000000101';
const SERVICE_YOGA_ID = '8d000000-0000-4000-8000-000000000102';
const SERVICE_SERIES_ID = '8d000000-0000-4000-8000-000000000103';
const SERIES_ID = '8d000000-0000-4000-8000-000000000201';
const FOREIGN_SERIES_ID = '8d000000-0000-4000-8000-000000000202';
const PAST_SESSION_ID = '8d000000-0000-4000-8000-000000000301';
const FUTURE_SESSION_ID = '8d000000-0000-4000-8000-000000000302';
const TRAINER_TOKEN = 'a'.repeat(64);
const BARBER_TOKEN = 'b'.repeat(64);

function jerusalemDateKey(date = new Date()) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    year: 'numeric', month: '2-digit', day: '2-digit', timeZone: 'Asia/Jerusalem',
  }).formatToParts(date).reduce((fields, part) => {
    fields[part.type] = part.value;
    return fields;
  }, {});
  return `${parts.year}-${parts.month}-${parts.day}`;
}

function shiftDate(dateKey, days) {
  const [year, month, day] = dateKey.split('-').map(Number);
  const value = new Date(Date.UTC(year, month - 1, day + days, 12));
  return `${value.getUTCFullYear()}-${String(value.getUTCMonth() + 1).padStart(2, '0')}-${String(value.getUTCDate()).padStart(2, '0')}`;
}

function makeSession({ id, serviceId, serviceName, date, start, end, status, capacity, occupied }) {
  const now = Date.now();
  return {
    session_id: id,
    service_id: serviceId,
    service_name: serviceName,
    session_date: date,
    start_time: start || new Date(now + 4 * 60 * 60 * 1000).toISOString(),
    end_time: end || new Date(now + 5 * 60 * 60 * 1000).toISOString(),
    session_mode: 'group',
    capacity,
    occupied_seats: occupied,
    session_status: status,
  };
}

function makeState(businessType = 'trainer') {
  const today = jerusalemDateKey();
  const trainerServices = [
    { id: SERVICE_STRENGTH_ID, profile_id: OWNER_ID, name: 'אימון כוח', duration_minutes: 45, price: 160, is_active: true },
    { id: SERVICE_YOGA_ID, profile_id: OWNER_ID, name: 'יוגה קבוצתית', duration_minutes: 60, price: 120, is_active: true },
    { id: SERVICE_SERIES_ID, profile_id: OWNER_ID, name: 'סדרה קיימת', duration_minutes: 45, price: 140, is_active: true },
  ];
  const services = businessType === 'barber'
    ? [{ id: SERVICE_STRENGTH_ID, profile_id: OWNER_ID, name: 'תספורת E2E', duration_minutes: 30, price: 100, is_active: true }]
    : trainerServices;
  const pastSession = makeSession({
    id: PAST_SESSION_ID,
    serviceId: SERVICE_STRENGTH_ID,
    serviceName: 'אימון כוח',
    date: today,
    start: new Date(Date.now() - 2 * 60 * 60 * 1000).toISOString(),
    end: new Date(Date.now() - 60 * 60 * 1000).toISOString(),
    status: 'completed',
    capacity: 3,
    occupied: 1,
  });
  const futureSession = makeSession({
    id: FUTURE_SESSION_ID,
    serviceId: SERVICE_YOGA_ID,
    serviceName: 'יוגה קבוצתית',
    date: shiftDate(today, 5),
    start: new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString(),
    end: new Date(Date.now() + 5 * 24 * 60 * 60 * 1000 + 60 * 60 * 1000).toISOString(),
    status: 'scheduled',
    capacity: 4,
    occupied: 1,
  });

  return {
    businessType,
    ownerId: OWNER_ID,
    businessName: businessType === 'trainer' ? 'סטודיו E2E' : 'מספרת E2E',
    businessSlug: businessType === 'trainer' ? 'trainer-e2e' : 'barber-e2e',
    businessInformation: { address: 'כתובת בדיקה', city: '', customer_information: '' },
    businessInformationSaveFails: false,
    weeklyHours: {},
    profileUpdateFilter: null,
    profileExists: true,
    signupMetadata: {},
    signupImmediateSession: false,
    profileInsertCount: 0,
    profileInsertFails: false,
    adminBusinesses: [],
    services,
    appointments: businessType === 'barber' ? [{
      id: '8d000000-0000-4000-8000-000000000701',
      profile_id: OWNER_ID,
      service_id: SERVICE_STRENGTH_ID,
      customer_id: '8d000000-0000-4000-8000-000000000702',
      customer_name: 'לקוח לניהול',
      customer_phone: '+972501234567',
      start_time: new Date(Date.now() + 60 * 60 * 1000).toISOString(),
      end_time: new Date(Date.now() + 90 * 60 * 1000).toISOString(),
      status: 'scheduled',
      cancelled_at: null,
      cancelled_by: null,
      cancellation_reason: null,
    }] : [],
    managementAppointment: null,
    managementTokenConsumed: false,
    cancellationWindowClosed: false,
    sessions: [pastSession, futureSession],
    registrations: new Map([
      [PAST_SESSION_ID, [{
        registration_id: '8d000000-0000-4000-8000-000000000401',
        customer_id: '8d000000-0000-4000-8000-000000000501',
        customer_name: 'מתאמנת לנוכחות',
        customer_phone: '+972501234567',
        registration_status: 'reserved',
        registered_at: new Date(Date.now() - 5 * 24 * 60 * 60 * 1000).toISOString(),
        cancelled_at: null,
      }]],
      [FUTURE_SESSION_ID, [{
        registration_id: '8d000000-0000-4000-8000-000000000402',
        customer_id: '8d000000-0000-4000-8000-000000000502',
        customer_name: 'מתאמנת לביטול',
        customer_phone: '+972509876543',
        registration_status: 'reserved',
        registered_at: new Date().toISOString(),
        cancelled_at: null,
      }]],
    ]),
    series: [
      {
        series_id: SERIES_ID,
        ownerId: OWNER_ID,
        service_id: SERVICE_SERIES_ID,
        service_name: 'סדרה קיימת',
        weekday: 1,
        starts_on: shiftDate(today, -7),
        ends_on: shiftDate(today, 21),
        local_start: '09:00:00',
        session_mode: 'group',
        capacity: 8,
        series_status: 'active',
        materialized_sessions: 4,
      },
      {
        series_id: FOREIGN_SERIES_ID,
        ownerId: OTHER_OWNER_ID,
        service_id: SERVICE_SERIES_ID,
        service_name: 'סדרה זרה',
        weekday: 2,
        starts_on: shiftDate(today, -2),
        ends_on: shiftDate(today, 26),
        local_start: '11:00:00',
        session_mode: 'group',
        capacity: 6,
        series_status: 'active',
        materialized_sessions: 4,
      },
    ],
    rpcCalls: [],
    trainerBookingBody: null,
    cancellationBody: null,
    barberBookingBody: null,
    blockedRequests: [],
    nextId: 600,
    publicSessions: [{
      session_id: '8d000000-0000-4000-8000-000000000601',
      session_date: shiftDate(today, 5),
      start_time: new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString(),
      end_time: new Date(Date.now() + 5 * 24 * 60 * 60 * 1000 + 45 * 60 * 1000).toISOString(),
      session_mode: 'group',
      capacity: 8,
      reserved_seats: 2,
      available_seats: 6,
      service_id: SERVICE_STRENGTH_ID,
      service_name: 'אימון כוח',
      price: 160,
    }],
  };
}

function serviceFor(state, serviceId) {
  return state.services.find(service => service.id === serviceId);
}

function updateOccupiedSeats(state, sessionId) {
  const session = state.sessions.find(row => row.session_id === sessionId);
  if (!session) return;
  session.occupied_seats = (state.registrations.get(sessionId) || [])
    .filter(row => ['reserved', 'attended'].includes(row.registration_status)).length;
}

async function installLocalMocks(page, state) {
  await page.route('**/*', async route => {
    const request = route.request();
    const url = new URL(request.url());
    const method = request.method();
    const json = (body, status = 200) => route.fulfill({
      status,
      contentType: 'application/json',
      body: JSON.stringify(body),
    });

    if (url.origin !== APP_ORIGIN) {
      state.blockedRequests.push(url.origin);
      return route.abort('blockedbyclient');
    }

    if (url.pathname === '/api/trainer/bookings' && method === 'POST') {
      state.trainerBookingBody = request.postDataJSON();
      return json({ resultCode: 'BOOKED', managementToken: TRAINER_TOKEN }, 201);
    }
    if (url.pathname === '/api/trainer/registration-management' && method === 'POST') {
      state.cancellationBody = request.postDataJSON();
      return json({ resultCode: 'CANCELLED' });
    }
    if (url.pathname === '/api/bookings' && method === 'POST') {
      state.barberBookingBody = request.postDataJSON();
      const service = serviceFor(state, state.barberBookingBody.serviceId);
      state.managementAppointment = {
        id: '8d000000-0000-4000-8000-000000000703',
        profile_id: state.ownerId,
        service_id: service.id,
        service_name: service.name,
        customer_id: '8d000000-0000-4000-8000-000000000704',
        customer_name: state.barberBookingBody.customerName,
        customer_phone: state.barberBookingBody.phone,
        business_name: state.businessName,
        start_time: new Date(`${state.barberBookingBody.localDate}T${state.barberBookingBody.localStart}:00`).toISOString(),
        end_time: new Date(new Date(`${state.barberBookingBody.localDate}T${state.barberBookingBody.localStart}:00`).getTime() + service.duration_minutes * 60_000).toISOString(),
        status: 'scheduled',
        can_cancel: true,
        cancellation_notice_hours: 24,
        cancelled_at: null,
        cancelled_by: null,
        cancellation_reason: null,
      };
      state.appointments.push(state.managementAppointment);
      return json({ resultCode: 'BOOKED', managementToken: BARBER_TOKEN }, 201);
    }
    if (url.pathname === '/api/booking-management' && method === 'POST') {
      const body = request.postDataJSON();
      if (body.token !== BARBER_TOKEN || !state.managementAppointment || state.managementTokenConsumed) {
        return json({ error: 'Invalid management link.' }, 404);
      }
      if (body.action === 'cancel') {
        if (state.cancellationWindowClosed) {
          return json({ resultCode: 'CANCELLATION_WINDOW_CLOSED' }, 409);
        }
        state.managementAppointment.status = 'cancelled';
        state.managementAppointment.can_cancel = false;
        state.managementAppointment.cancelled_by = 'customer';
        state.managementAppointment.cancellation_reason = body.reason;
        state.managementTokenConsumed = true;
        return json({ resultCode: 'CANCELLED' });
      }
      return json(state.managementAppointment);
    }
    if (url.pathname === '/api/admin/businesses') {
      if (request.headers().authorization !== 'Bearer local-e2e-access-token') {
        return json({ error: 'Authentication required.' }, 401);
      }
      if (method === 'GET') return json({ businesses: state.adminBusinesses });
      if (method === 'POST') {
        const body = request.postDataJSON();
        const business = {
          id: OTHER_OWNER_ID,
          business_name: body.businessName,
          slug: body.slug,
          business_type: body.businessType,
          business_status: 'suspended',
        };
        state.adminBusinesses.push(business);
        return json({ businessId: business.id, invitationSent: true, businessStatus: 'suspended' }, 201);
      }
      if (method === 'PATCH') {
        const body = request.postDataJSON();
        const business = state.adminBusinesses.find(row => row.id === body.businessId);
        if (!business) return json({ error: 'Business not found.' }, 404);
        business.business_status = body.businessStatus;
        return json(body);
      }
    }
    if (url.pathname.startsWith('/api/')) {
      state.blockedRequests.push(`${method} ${url.pathname}`);
      return json({ error: 'Unexpected E2E API request.' }, 404);
    }

    if (url.pathname === '/mock-supabase/auth/v1/signup' && method === 'POST') {
      state.signupMetadata = request.postDataJSON().data || {};
      const user = {
        id: state.ownerId,
        aud: 'authenticated',
        role: 'authenticated',
        email: 'owner@example.test',
        app_metadata: { provider: 'email', providers: ['email'] },
        user_metadata: state.signupMetadata,
        created_at: '2026-01-01T00:00:00.000Z',
      };
      return json(state.signupImmediateSession ? {
        user,
        access_token: 'local-e2e-access-token',
        token_type: 'bearer',
        expires_in: 3600,
        refresh_token: 'local-e2e-refresh-token',
      } : { user, session: null });
    }
    if (url.pathname === '/mock-supabase/auth/v1/token' && method === 'POST') {
      const user = {
        id: state.ownerId,
        aud: 'authenticated',
        role: 'authenticated',
        email: 'owner@example.test',
        app_metadata: { provider: 'email', providers: ['email'] },
        user_metadata: state.signupMetadata,
        created_at: '2026-01-01T00:00:00.000Z',
      };
      return json({
        access_token: 'local-e2e-access-token',
        token_type: 'bearer',
        expires_in: 3600,
        expires_at: Math.floor(Date.now() / 1000) + 3600,
        refresh_token: 'local-e2e-refresh-token',
        user,
      });
    }
    if (url.pathname === '/mock-supabase/auth/v1/user') {
      return json({
        id: state.ownerId,
        aud: 'authenticated',
        role: 'authenticated',
        email: 'owner@example.test',
        app_metadata: { provider: 'email', providers: ['email'] },
        user_metadata: {},
        created_at: '2026-01-01T00:00:00.000Z',
      });
    }
    if (url.pathname === '/mock-supabase/rest/v1/profiles' && method === 'POST') {
      if (state.profileInsertFails) {
        return json({ message: 'Profile creation failed in E2E fixture.' }, 403);
      }
      const profile = request.postDataJSON()[0];
      state.profileExists = true;
      state.profileInsertCount += 1;
      state.businessName = profile.business_name;
      state.businessSlug = profile.slug;
      state.businessType = profile.business_type;
      return json(null, 201);
    }
    if (url.pathname === '/mock-supabase/rest/v1/profiles' && method === 'PATCH') {
      state.profileUpdateFilter = url.searchParams.get('id');
      if (state.businessInformationSaveFails) {
        return json({ message: 'Profile update rejected by E2E fixture.' }, 403);
      }
      const updates = request.postDataJSON();
      if (Object.hasOwn(updates, 'weekly_hours')) {
        state.weeklyHours = updates.weekly_hours;
      } else {
        state.businessInformation = { ...state.businessInformation, ...updates };
      }
      return json({ id: state.ownerId, ...state.businessInformation, weekly_hours: state.weeklyHours });
    }
    if (url.pathname === '/mock-supabase/rest/v1/profiles' && method === 'GET') {
      if (!state.profileExists) return json([]);
      return json({
        id: state.ownerId,
        business_name: state.businessName,
        slug: state.businessSlug,
        ...state.businessInformation,
        weekly_hours: state.weeklyHours,
        cancellation_notice_hours: 24,
        business_type: state.businessType,
      });
    }
    if (url.pathname === '/mock-supabase/rest/v1/services' && method === 'POST') {
      const inserted = request.postDataJSON();
      const service = {
        id: `8d000000-0000-4000-8000-${String(state.nextId++).padStart(12, '0')}`,
        ...inserted,
        is_active: true,
      };
      state.services.push(service);
      return json(service, 201);
    }
    if (url.pathname === '/mock-supabase/rest/v1/services') {
      return json(state.services);
    }
    if (url.pathname === '/mock-supabase/rest/v1/appointments') {
      return json(state.appointments);
    }
    if (url.pathname === '/mock-supabase/rest/v1/customers') {
      return json([]);
    }
    if (url.pathname.startsWith('/mock-supabase/rest/v1/rpc/')) {
      const rpcName = url.pathname.split('/').at(-1);
      const args = request.postDataJSON() || {};
      state.rpcCalls.push({ name: rpcName, args });
      switch (rpcName) {
        case 'public_business_type':
          return json(state.businessType);
        case 'public_business_is_active':
          return json(true);
        case 'public_booking_catalog':
          return json(state.businessType === 'barber' ? state.services.filter(service => service.is_active).map(service => ({
            business_name: state.businessName,
            address: state.businessInformation.address,
            gallery_urls: [],
            service_id: service.id,
            service_name: service.name,
            duration_minutes: service.duration_minutes,
            price: service.price,
            city: state.businessInformation.city,
            customer_information: state.businessInformation.customer_information,
            cancellation_notice_hours: 24,
          })) : [{
            business_name: 'סטודיו E2E',
            address: state.businessInformation.address,
            gallery_urls: [],
            service_id: SERVICE_STRENGTH_ID,
            service_name: 'אימון כוח',
            duration_minutes: 45,
            price: 160,
            city: state.businessInformation.city,
            customer_information: state.businessInformation.customer_information,
            cancellation_notice_hours: 24,
          }]);
        case 'public_available_slots':
          return json([{ start_at: new Date(Date.now() + 2 * 24 * 60 * 60 * 1000).toISOString(), local_label: '10:00' }]);
        case 'owner_transition_appointment': {
          const appointment = state.appointments.find(row => row.id === args.p_appointment_id);
          if (appointment) appointment.status = args.p_to_status;
          return json(appointment ? 'UPDATED' : 'NOT_FOUND');
        }
        case 'trainer_public_sessions':
          return json(state.publicSessions);
        case 'trainer_owner_list_sessions':
          return json(state.sessions.filter(session => session.session_date >= args.p_from && session.session_date <= args.p_through));
        case 'trainer_owner_list_registrations':
          return json(state.registrations.get(args.p_session_id) || []);
        case 'trainer_owner_list_series':
          return json(state.series.filter(series => series.ownerId === state.ownerId).map(series => ({
            series_id: series.series_id,
            service_id: series.service_id,
            service_name: series.service_name,
            weekday: series.weekday,
            starts_on: series.starts_on,
            ends_on: series.ends_on,
            local_start: series.local_start,
            session_mode: series.session_mode,
            capacity: series.capacity,
            series_status: series.series_status,
            materialized_sessions: series.materialized_sessions,
          })));
        case 'trainer_owner_create_session': {
          const sessionId = `8d000000-0000-4000-8000-${String(state.nextId++).padStart(12, '0')}`;
          const service = serviceFor(state, args.p_service_id);
          const startTime = new Date(`${args.p_local_date}T${args.p_local_start}:00Z`);
          state.sessions.push({
            session_id: sessionId,
            service_id: args.p_service_id,
            service_name: service?.name || 'שירות E2E',
            session_date: args.p_local_date,
            start_time: startTime.toISOString(),
            end_time: new Date(startTime.getTime() + (service?.duration_minutes || 45) * 60_000).toISOString(),
            session_mode: args.p_session_mode,
            capacity: args.p_capacity,
            occupied_seats: 0,
            session_status: 'scheduled',
          });
          state.registrations.set(sessionId, []);
          return json(sessionId);
        }
        case 'trainer_owner_create_series': {
          const seriesId = `8d000000-0000-4000-8000-${String(state.nextId++).padStart(12, '0')}`;
          const service = serviceFor(state, args.p_service_id);
          state.series.unshift({
            series_id: seriesId,
            ownerId: state.ownerId,
            service_id: args.p_service_id,
            service_name: service?.name || 'סדרה E2E',
            weekday: args.p_weekday,
            starts_on: args.p_starts_on,
            ends_on: args.p_ends_on,
            local_start: `${args.p_local_start}:00`,
            session_mode: args.p_session_mode,
            capacity: args.p_capacity,
            series_status: 'active',
            materialized_sessions: 4,
          });
          return json(seriesId);
        }
        case 'trainer_owner_extend_series': {
          const series = state.series.find(row => row.series_id === args.p_series_id && row.ownerId === state.ownerId);
          if (series) {
            series.ends_on = args.p_through_date;
            series.materialized_sessions += 2;
          }
          return json(2);
        }
        case 'trainer_owner_cancel_series': {
          const series = state.series.find(row => row.series_id === args.p_series_id && row.ownerId === state.ownerId);
          if (series) series.series_status = 'cancelled';
          return json(true);
        }
        case 'trainer_owner_set_capacity': {
          const session = state.sessions.find(row => row.session_id === args.p_session_id);
          if (session) session.capacity = args.p_capacity;
          return json(Boolean(session));
        }
        case 'trainer_owner_set_registration_status': {
          const row = [...state.registrations.values()].flat().find(item => item.registration_id === args.p_registration_id);
          if (row) row.registration_status = args.p_status;
          const session = state.sessions.find(item => state.registrations.get(item.session_id)?.includes(row));
          if (session) updateOccupiedSeats(state, session.session_id);
          return json(Boolean(row));
        }
        case 'trainer_owner_cancel_session': {
          const session = state.sessions.find(row => row.session_id === args.p_session_id);
          if (session) session.session_status = 'cancelled';
          return json(Boolean(session));
        }
        case 'trainer_owner_complete_session': {
          const session = state.sessions.find(row => row.session_id === args.p_session_id);
          if (session) session.session_status = 'completed';
          return json(Boolean(session));
        }
        default:
          state.blockedRequests.push(`unexpected RPC ${rpcName}`);
          return json({ message: 'Unexpected RPC in E2E fixture.' }, 404);
      }
    }

    return route.continue();
  });
}

async function loginOwner(page, businessType) {
  await page.goto('/');
  await page.getByLabel('כתובת אימייל').fill('owner@example.test');
  await page.getByLabel('סיסמה').fill('local-e2e-password');
  await page.getByRole('button', { name: 'התחברות' }).click();
  await page.waitForURL('**/panel', { timeout: 10_000 });
  await expect(page.getByRole('heading', {
    name: businessType === 'trainer' ? 'סטודיו E2E' : 'מספרת E2E',
    level: 1,
  })).toBeVisible();
}

test('trainer owner manages sessions, registrations, attendance, and persistent series', async ({ page }) => {
  const state = makeState('trainer');
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);

  await page.getByRole('tab', { name: 'סדרות' }).click();
  await expect(page.getByRole('button', { name: /סדרה קיימת/ })).toBeVisible();
  await expect(page.getByText('סדרה זרה', { exact: false })).toHaveCount(0);
  const listCall = state.rpcCalls.find(call => call.name === 'trainer_owner_list_series');
  expect(listCall?.args).toEqual({});
  await page.getByRole('tab', { name: 'מפגשים' }).click();

  await page.getByRole('button', { name: /אימון כוח.*1\/3 מקומות/ }).click();
  await expect(page.getByText('מתאמנת לנוכחות')).toBeVisible();
  await page.getByRole('button', { name: 'נכח/ה' }).click();
  await expect(page.getByText('נכח/ה')).toBeVisible();

  await page.getByRole('button', { name: /יוגה קבוצתית.*1\/4 מקומות/ }).click();
  await expect(page.getByText('מתאמנת לביטול')).toBeVisible();
  await page.getByRole('button', { name: 'ביטול הרשמה' }).click();
  await expect(page.getByText('בוטל', { exact: true })).toBeVisible();

  await page.getByLabel('קיבולת').fill('6');
  await page.getByRole('button', { name: 'שמירה' }).click();
  await expect(page.getByRole('button', { name: /0\/6 מקומות/ })).toBeVisible();

  const createSessionForm = page.locator('form').filter({ has: page.getByRole('button', { name: 'הוספת אימון' }) });
  await createSessionForm.getByLabel('תאריך').fill(shiftDate(jerusalemDateKey(), 8));
  await createSessionForm.getByLabel('שעה').fill('11:30');
  await createSessionForm.getByRole('button', { name: 'הוספת אימון' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'האימון נוסף ליומן' })).toBeVisible();
  expect(state.rpcCalls.some(call => call.name === 'trainer_owner_create_session')).toBe(true);

  await page.getByRole('tab', { name: 'סדרות' }).click();
  await page.getByRole('button', { name: /סדרה קיימת/ }).click();
  await page.getByLabel('הארכה עד').fill(shiftDate(jerusalemDateKey(), 70));
  await page.getByRole('button', { name: 'הארכה' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'נוספו 2 מפגשים' })).toBeVisible();
  await expect.poll(() => state.rpcCalls.some(call => call.name === 'trainer_owner_extend_series' && call.args.p_series_id === SERIES_ID)).toBe(true);

  await page.reload();
  await expect(page.getByText('ניהול אימונים', { exact: true }).first()).toBeVisible();
  await page.getByRole('tab', { name: 'סדרות' }).click();
  await expect(page.getByRole('button', { name: /סדרה קיימת/ })).toBeVisible();
  await page.getByRole('button', { name: /סדרה קיימת/ }).click();
  page.once('dialog', dialog => dialog.accept());
  await page.getByRole('button', { name: 'ביטול מפגשים עתידיים' }).click();
  await expect(page.getByText('בוטלה', { exact: true })).toBeVisible();

  const createSeriesForm = page.locator('form').filter({ has: page.getByRole('button', { name: 'יצירת סדרה' }) });
  await createSeriesForm.getByRole('button', { name: 'יצירת סדרה' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'הסדרה נוצרה' })).toBeVisible();
  await page.reload();
  await expect(page.getByText('ניהול אימונים', { exact: true }).first()).toBeVisible();
  await page.getByRole('tab', { name: 'סדרות' }).click();
  await expect(page.getByRole('button', { name: /אימון כוח/ })).toBeVisible();
  await expect(page.getByText('סדרה זרה', { exact: false })).toHaveCount(0);
  expect(state.blockedRequests).toEqual([]);
});

test('public trainer booking returns a cancellation link and cancellation consumes it', async ({ page }) => {
  const state = makeState('trainer');
  await installLocalMocks(page, state);
  await page.goto('/trainer-e2e');
  await expect(page.getByRole('heading', { name: 'סטודיו E2E' })).toBeVisible();
  await page.getByRole('button', { name: /אימון כוח.*6 מקומות פנויים/ }).click();
  await page.getByLabel('שם מלא').fill('משתתפת E2E');
  await page.getByLabel('טלפון נייד').fill('0501234567');
  await page.getByRole('button', { name: 'הרשמה לאימון' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'נרשמתם לאימון' })).toBeVisible();
  expect(state.trainerBookingBody).toMatchObject({ slug: 'trainer-e2e', sessionId: state.publicSessions[0].session_id });

  await page.getByRole('link', { name: 'קישור לביטול הרשמה' }).click();
  await expect(page.getByRole('heading', { name: 'ביטול הרשמה לאימון' })).toBeVisible();
  await page.getByLabel('סיבה לביטול (לא חובה)').fill('שינוי בתוכניות');
  await page.getByRole('button', { name: 'אישור ביטול' }).click();
  await expect(page.getByRole('status').filter({ hasText: 'ההרשמה בוטלה' })).toBeVisible();
  expect(state.cancellationBody).toEqual({ token: TRAINER_TOKEN, reason: 'שינוי בתוכניות' });
  expect(state.blockedRequests).toEqual([]);
});

test('barber onboarding, service setup, public booking, cancellation, and appointment management', async ({ page }) => {
  const state = makeState('barber');
  const browserConsole = [];
  page.on('console', message => browserConsole.push(message.text()));
  state.profileExists = false;
  await installLocalMocks(page, state);

  await page.goto('/');
  await page.getByRole('button', { name: 'פתיחת עסק חדש' }).click();
  await page.getByLabel('שם העסק').fill('מספרת E2E');
  await page.getByLabel('כתובת לעמוד העסק').fill('barber-e2e');
  await page.getByLabel('כתובת אימייל').fill('owner@example.test');
  await page.getByLabel('סיסמה').fill('local-e2e-password');
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('לאמת את הדוא״ל');
  expect(state.profileInsertCount).toBe(0);

  await loginOwner(page, state.businessType);
  expect(state.profileInsertCount).toBe(1);
  await page.getByRole('button', { name: 'שירותים', exact: true }).click();
  await page.getByLabel('שם השירות').fill('תספורת ועיצוב');
  await page.getByLabel('משך בדקות').fill('45');
  await page.getByLabel('מחיר בש״ח').fill('150');
  await page.getByRole('button', { name: 'הוספת שירות', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('השירות נוסף');
  await expect(page.getByRole('heading', { name: 'תספורת ועיצוב' })).toBeVisible();

  await page.goto('/barber-e2e');
  await expect(page.getByRole('heading', { name: 'מספרת E2E', level: 1 })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'קביעת תור' })).toBeVisible();
  await page.getByRole('button', { name: /תספורת ועיצוב/ }).click();
  const bookingDate = shiftDate(jerusalemDateKey(), 2);
  await page.locator('#booking-date').fill(bookingDate);
  await page.getByRole('button', { name: '10:00' }).click();
  await page.getByLabel('שם מלא').fill('לקוח E2E');
  await page.getByLabel('טלפון נייד').fill('0501234567');
  await page.getByRole('button', { name: 'קביעת תור' }).click();
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();
  expect(browserConsole.some(message => message.includes('0501234567') || message.includes('לקוח E2E'))).toBe(false);
  expect(state.barberBookingBody).toMatchObject({ slug: 'barber-e2e', serviceId: state.services[1].id });
  expect(state.blockedRequests).toEqual([]);

  await page.goto(`/manage#${BARBER_TOKEN}`);
  await expect(page.getByText('תספורת ועיצוב')).toBeVisible();
  await page.getByLabel('סיבת ביטול (לא חובה)').fill('שינוי בתוכניות');
  await page.getByRole('button', { name: 'ביטול התור' }).click();
  await expect(page.getByRole('status')).toContainText('התור בוטל');
  await expect(page.getByText('בוטל', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'ביטול התור' })).toHaveCount(0);
  await expect(page.locator('main').getByRole('alert')).toHaveCount(0);
  expect(new URL(page.url()).hash).toBe('');
  expect(state.managementTokenConsumed).toBe(true);

  await loginOwner(page, state.businessType);
  await expect(page.getByRole('button', { name: /יומן/ })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'מספרת E2E', level: 1 })).toBeVisible();
  await page.getByRole('button', { name: 'הושלם', exact: true }).click();
  await expect(page.getByText('הושלם', { exact: true })).toBeVisible();
  expect(state.blockedRequests).toEqual([]);
});

test('barber cancellation deadline failure preserves the appointment', async ({ page }) => {
  const state = makeState('barber');
  state.cancellationWindowClosed = true;
  state.managementAppointment = {
    business_name: state.businessName,
    service_name: 'תספורת E2E',
    start_time: new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString(),
    status: 'scheduled',
    can_cancel: true,
    cancellation_notice_hours: 24,
  };
  await installLocalMocks(page, state);
  await page.goto(`/manage#${BARBER_TOKEN}`);
  await page.getByRole('button', { name: 'ביטול התור' }).click();
  await expect(page.locator('main').getByRole('alert')).toContainText('מועד הביטול האחרון עבר');
  await expect(page.getByText('מתוכנן', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'ביטול התור' })).toBeVisible();
  expect(state.managementTokenConsumed).toBe(false);
  expect(state.blockedRequests).toEqual([]);
});

test('confirmed signup retries a failed profile creation after sign-in', async ({ page }) => {
  const state = makeState('barber');
  state.profileExists = false;
  state.profileInsertFails = true;
  state.signupMetadata = { booking_signup: {
    business_name: state.businessName, slug: state.businessSlug, business_type: state.businessType,
  } };
  await installLocalMocks(page, state);
  await page.goto('/');
  await page.getByLabel('כתובת אימייל').fill('owner@example.test');
  await page.getByLabel('סיסמה').fill('local-e2e-password');
  await page.getByRole('button', { name: 'התחברות' }).click();
  await expect(page.locator('main').getByRole('alert')).toContainText('פתיחת העסק לא הושלמה');
  expect(state.profileInsertCount).toBe(0);
  state.profileInsertFails = false;
  await page.getByRole('button', { name: 'התחברות' }).click();
  await page.waitForURL('**/panel');
  expect(state.profileInsertCount).toBe(1);
  expect(state.blockedRequests).toEqual([]);
});

test('signup with an immediate session creates the owner profile', async ({ page }) => {
  const state = makeState('barber');
  state.profileExists = false;
  state.signupImmediateSession = true;
  await installLocalMocks(page, state);
  await page.goto('/');
  await page.getByRole('button', { name: 'פתיחת עסק חדש' }).click();
  await page.getByLabel('שם העסק').fill('מספרת E2E');
  await page.getByLabel('כתובת לעמוד העסק').fill('barber-e2e');
  await page.getByLabel('כתובת אימייל').fill('owner@example.test');
  await page.getByLabel('סיסמה').fill('local-e2e-password');
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('העסק נפתח');
  expect(state.profileInsertCount).toBe(1);
  expect(state.blockedRequests).toEqual([]);
});

test('existing owner profile is preserved despite invalid pending metadata', async ({ page }) => {
  const state = makeState('barber');
  state.signupMetadata = { booking_signup: { slug: 'invalid slug' } };
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);
  expect(state.profileInsertCount).toBe(0);
  expect(state.businessName).toBe('מספרת E2E');
  expect(state.blockedRequests).toEqual([]);
});

test('platform admin creates and activates a business on a mobile viewport', async ({ page }) => {
  const state = makeState('barber');
  await page.setViewportSize({ width: 390, height: 844 });
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);
  await page.goto('/admin');
  await expect(page.getByRole('heading', { name: 'ניהול עסקים' })).toBeVisible();
  await page.getByLabel('אימייל בעל/ת העסק').fill('new-owner@example.test');
  await page.getByLabel('שם העסק').fill('עסק חדש');
  await page.getByLabel('כתובת העסק', { exact: true }).fill('new-business');
  await page.getByLabel('סוג העסק').selectOption('trainer');
  await page.getByRole('button', { name: 'יצירת עסק ושליחת הזמנה' }).click();
  await expect(page.getByRole('status')).toContainText('ההזמנה נשלחה');
  const row = page.getByRole('row').filter({ hasText: 'עסק חדש' });
  await expect(row).toContainText('מושהה');
  await row.getByRole('button', { name: 'הפעלה' }).click();
  await expect(row).toContainText('פעיל');
  expect(state.blockedRequests).toEqual([]);
});

test('owner business information loads, saves, and appears on the public booking page', async ({ page }) => {
  const state = makeState('barber');
  state.businessInformation = {
    address: 'רחוב ישן 1',
    city: 'חיפה',
    customer_information: 'יש חניה בחצר.',
  };
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);
  await page.getByRole('button', { name: 'העסק שלי', exact: true }).click();

  const address = page.getByLabel('כתובת העסק');
  const city = page.getByLabel('עיר');
  const information = page.getByRole('textbox', { name: 'מידע ללקוחות' });
  await expect(address).toHaveValue('רחוב ישן 1');
  await expect(city).toHaveValue('חיפה');
  await expect(information).toHaveValue('יש חניה בחצר.');
  await expect(address).toHaveAttribute('maxlength', '300');
  await expect(city).toHaveAttribute('maxlength', '100');
  await expect(information).toHaveAttribute('maxlength', '3000');

  await address.fill('שדרות החדשות 12');
  await city.fill('תל אביב');
  await information.fill('חניה ברחוב. נא להגיע בזמן.');
  await page.getByRole('button', { name: 'שמירת כתובת ומידע ללקוחות' }).click();
  await expect(page.getByRole('status')).toContainText('נשמרו ומוצגים בעמוד ההזמנות');
  expect(state.businessInformation).toEqual({
    address: 'שדרות החדשות 12',
    city: 'תל אביב',
    customer_information: 'חניה ברחוב. נא להגיע בזמן.',
  });
  expect(state.profileUpdateFilter).toBe(`eq.${OWNER_ID}`);

  await page.reload();
  await page.getByRole('button', { name: 'העסק שלי', exact: true }).click();
  await expect(page.getByLabel('כתובת העסק')).toHaveValue('שדרות החדשות 12');
  await expect(page.getByLabel('עיר')).toHaveValue('תל אביב');
  await expect(page.getByRole('textbox', { name: 'מידע ללקוחות' })).toHaveValue('חניה ברחוב. נא להגיע בזמן.');

  await page.goto('/barber-e2e');
  await expect(page.getByRole('heading', { name: 'מידע ללקוחות' })).toBeVisible();
  await expect(page.getByText('חניה ברחוב. נא להגיע בזמן.')).toBeVisible();
  await expect(page.getByText('שדרות החדשות 12, תל אביב')).toBeVisible();
  expect(state.blockedRequests).toEqual([]);
});

test('owner business information save failure keeps the draft and reports an error', async ({ page }) => {
  const state = makeState('barber');
  state.businessInformationSaveFails = true;
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);
  await page.getByRole('button', { name: 'העסק שלי', exact: true }).click();

  await page.getByLabel('כתובת העסק').fill('כתובת שעדיין לא נשמרה');
  await page.getByLabel('עיר').fill('ירושלים');
  await page.getByRole('textbox', { name: 'מידע ללקוחות' }).fill('הטיוטה נשארת לאחר שגיאה.');
  await page.getByRole('button', { name: 'שמירת כתובת ומידע ללקוחות' }).click();

  await expect(page.getByRole('form', { name: 'כתובת ומידע ללקוחות' }).getByRole('alert'))
    .toContainText('לא ניתן לשמור את פרטי העסק');
  await expect(page.getByLabel('כתובת העסק')).toHaveValue('כתובת שעדיין לא נשמרה');
  await expect(page.getByLabel('עיר')).toHaveValue('ירושלים');
  await expect(page.getByRole('textbox', { name: 'מידע ללקוחות' })).toHaveValue('הטיוטה נשארת לאחר שגיאה.');
  expect(state.businessInformation).toEqual({ address: 'כתובת בדיקה', city: '', customer_information: '' });
  expect(state.blockedRequests).toEqual([]);
});

test('owner can edit and persist minute-accurate weekly opening hours', async ({ page }) => {
  const state = makeState('barber');
  state.weeklyHours = {
    0: { is_open: true, start: '08:15', end: '16:45' },
    2: null,
  };
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);
  await page.getByRole('button', { name: 'העסק שלי', exact: true }).click();

  await expect(page.getByRole('checkbox', { name: 'ראשון' })).toBeChecked();
  await expect(page.getByRole('textbox', { name: 'ראשון: שעת פתיחה' })).toHaveValue('08:15');
  await expect(page.getByRole('textbox', { name: 'ראשון: שעת סגירה' })).toHaveValue('16:45');
  await page.getByRole('checkbox', { name: 'ראשון' }).uncheck();
  await page.getByRole('checkbox', { name: 'שלישי' }).check();
  await page.getByRole('textbox', { name: 'שלישי: שעת פתיחה' }).fill('09:30');
  await page.getByRole('textbox', { name: 'שלישי: שעת סגירה' }).fill('18:15');
  await page.getByRole('button', { name: 'שמור שעות פעילות' }).click();

  await expect(page.getByRole('status')).toContainText('שעות הפעילות נשמרו');
  expect(state.profileUpdateFilter).toBe(`eq.${OWNER_ID}`);
  expect(state.weeklyHours['0']).toMatchObject({ is_open: false, start: '08:15', end: '16:45' });
  expect(state.weeklyHours['2']).toMatchObject({ is_open: true, start: '09:30', end: '18:15' });
  expect(Object.keys(state.weeklyHours)).toHaveLength(7);
  expect(state.blockedRequests).toEqual([]);
});

test('owner weekly-hours save failure preserves the last saved schedule', async ({ page }) => {
  const state = makeState('barber');
  state.weeklyHours = {
    0: { is_open: true, start: '08:15', end: '16:45' },
  };
  state.businessInformationSaveFails = true;
  await installLocalMocks(page, state);
  await loginOwner(page, state.businessType);
  await page.getByRole('button', { name: 'העסק שלי', exact: true }).click();
  await page.getByRole('textbox', { name: 'ראשון: שעת פתיחה' }).fill('09:15');
  await page.getByRole('button', { name: 'שמור שעות פעילות' }).click();

  await expect(page.getByText('לא ניתן לשמור את שעות הפעילות. בדקו את ההתחברות והרשאות העסק ונסו שוב'))
    .toBeVisible();
  await expect(page.getByRole('textbox', { name: 'ראשון: שעת פתיחה' })).toHaveValue('09:15');
  expect(state.weeklyHours).toEqual({
    0: { is_open: true, start: '08:15', end: '16:45' },
  });
  expect(state.profileUpdateFilter).toBe(`eq.${OWNER_ID}`);
  expect(state.blockedRequests).toEqual([]);
});
