import { expect, test } from '@playwright/test';

const paths = [
  '/api/bookings',
  '/api/trainer/bookings',
  '/api/booking-management',
  '/api/trainer/registration-management',
];

test('public APIs reject malformed and non-object JSON before database access', async ({ request }) => {
  for (const path of paths) {
    for (const payload of ['null', '[]', '"text"', '42', 'true', '{']) {
      const response = await request.post(path, {
        headers: { 'content-type': 'application/json' },
        data: payload,
      });

      expect(response.status(), `${path} with ${payload}`).toBe(400);
      expect(await response.json()).toHaveProperty('error');
      expect(response.headers()['cache-control']).toBe('no-store');
    }
  }
});

test('admin API rejects unauthenticated requests before performing actions', async ({ request }) => {
  for (const method of ['GET', 'POST', 'PATCH']) {
    for (const authorization of [undefined, 'Basic invalid', 'Bearer']) {
      const response = await request.fetch('/api/admin/businesses', {
        method,
        headers: authorization ? { authorization } : {},
        ...(method === 'GET' ? {} : { data: {} }),
      });
      expect(response.status(), `${method} ${authorization || 'no authorization'}`).toBe(401);
      expect(await response.json()).toEqual({ error: 'Authentication required.' });
      expect(response.headers()['cache-control']).toBe('no-store');
    }
  }
});
