import { expect, test } from '@playwright/test';

const appOrigin = 'http://127.0.0.1:3188';
const sessionId = process.env.PHASE2_E2E_TRAINER_SESSION_ID;

function ipHeaders(address) {
  return {
    'x-forwarded-for': address,
    'x-real-ip': '203.0.113.200',
  };
}

test('booking APIs reject forged client IP headers before database access', async ({ request }) => {
  const forgedHeaders = {
    'x-real-ip': '198.51.100.10',
    'x-forwarded-for': 'not-an-ip',
  };
  const forgedBooking = await request.post('/api/bookings', {
    headers: forgedHeaders,
    data: {
      slug: 'fixture-business-b',
      serviceId: 'ffffffff-ffff-4fff-8fff-ffffffffffff',
      localDate: '2030-01-02',
      localStart: '10:00',
      customerName: 'Forged IP probe',
      phone: '0503456789',
    },
  });
  expect(forgedBooking.status()).toBe(503);
  expect(await forgedBooking.json()).toEqual({ error: 'שירות ההזמנות אינו מוגדר כראוי.' });

  const forgedTrainerBooking = await request.post('/api/trainer/bookings', {
    headers: forgedHeaders,
    data: { slug: 'fixture-business-b', sessionId: '00000000-0000-4000-8000-000000000001', customerName: 'Forged IP probe', phone: '0503456789' },
  });
  expect(forgedTrainerBooking.status()).toBe(503);
  expect(await forgedTrainerBooking.json()).toEqual({ error: 'שירות ההרשמה אינו מוגדר כראוי.' });
});

test('real trainer booking API enforces tenant, capacity, and one-use cancellation', async ({ request }) => {
  expect(new URL(appOrigin).hostname).toBe('127.0.0.1');
  expect(sessionId).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i);
  const validIpBooking = await request.post('/api/bookings', {
    headers: ipHeaders('198.51.100.21'),
    data: {
      slug: 'fixture-business-b',
      serviceId: 'ffffffff-ffff-4fff-8fff-ffffffffffff',
      localDate: '2030-01-02',
      localStart: '10:00',
      customerName: 'Signed IP probe',
      phone: '0503456789',
    },
  });
  expect(validIpBooking.status()).toBe(400);
  expect(await validIpBooking.json()).toMatchObject({ resultCode: 'SERVICE_NOT_FOUND' });

  async function book(slug, name, phone, ip) {
    const response = await request.post('/api/trainer/bookings', {
      headers: ipHeaders(ip),
      data: { slug, sessionId, customerName: name, phone },
    });
    return { response, body: await response.json() };
  }

  const invalidPhone = await book(
    'fixture-business-b', 'Invalid phone probe', '0501234567', '198.51.100.18',
  );
  expect(invalidPhone.response.status()).toBe(400);

  const wrongTenant = await book(
    'synthetic-trainer-a', 'Wrong tenant probe', '0503456789', '198.51.100.11',
  );
  expect(wrongTenant.response.status()).toBe(404);
  expect(wrongTenant.body.resultCode).toBe('SESSION_UNAVAILABLE');

  const first = await book(
    'fixture-business-b', 'API integration participant one', '0503456789', '198.51.100.12',
  );
  expect(first.response.status()).toBe(201);
  expect(first.body.resultCode).toBe('BOOKED');
  expect(first.body.managementToken).toMatch(/^[0-9a-f]{64}$/);

  const second = await book(
    'fixture-business-b', 'API integration participant two', '0523456789', '198.51.100.13',
  );
  expect(second.response.status()).toBe(201);
  expect(second.body.resultCode).toBe('BOOKED');

  const full = await book(
    'fixture-business-b', 'API integration participant three', '0543456789', '198.51.100.14',
  );
  expect(full.response.status()).toBe(409);
  expect(full.body.resultCode).toBe('SESSION_FULL');

  const unknownToken = await request.post('/api/trainer/registration-management', {
    headers: { 'x-real-ip': '198.51.100.19' },
    data: { token: 'f'.repeat(64), reason: '' },
  });
  expect(unknownToken.status()).toBe(404);
  const malformedToken = await request.post('/api/trainer/registration-management', {
    headers: { 'x-real-ip': '198.51.100.20' },
    data: { token: 'not-a-token', reason: '' },
  });
  expect(malformedToken.status()).toBe(404);

  const cancellation = await request.post('/api/trainer/registration-management', {
    headers: { 'x-real-ip': '198.51.100.15' },
    data: { token: first.body.managementToken, reason: 'E2E cancellation' },
  });
  expect(cancellation.status()).toBe(200);
  expect(await cancellation.json()).toEqual({ resultCode: 'CANCELLED' });

  const replay = await request.post('/api/trainer/registration-management', {
    headers: { 'x-real-ip': '198.51.100.16' },
    data: { token: first.body.managementToken, reason: '' },
  });
  expect(replay.status()).toBe(404);

  const freedSeat = await book(
    'fixture-business-b', 'API integration participant four', '0583456789', '198.51.100.17',
  );
  expect(freedSeat.response.status()).toBe(201);
  expect(freedSeat.body.resultCode).toBe('BOOKED');
});
