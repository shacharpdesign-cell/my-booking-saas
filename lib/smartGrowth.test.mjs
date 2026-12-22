import test from 'node:test';
import assert from 'node:assert/strict';
import { calculateAnalytics, generateSmartRecommendations } from './smartGrowth.mjs';

const now = new Date('2026-12-18T12:00:00Z');

test('calculates booking and revenue opportunity analytics honestly', () => {
  const analytics = calculateAnalytics({
    now,
    rangeFrom: '2026-12-01', rangeThrough: '2026-12-31',
    services: [{ id:'svc-1', name:'Cut', price:180 }],
    appointments: [
      { id:'a', service_id:'svc-1', start_time:'2026-12-10T10:00:00Z', status:'completed' },
      { id:'b', service_id:'svc-1', start_time:'2026-12-11T11:00:00Z', status:'scheduled' },
      { id:'c', service_id:'svc-1', start_time:'2026-12-12T12:00:00Z', status:'cancelled' },
    ],
    customers: [{ id:'c1', visits:2, completed:2, created_at:'2026-12-01T10:00:00Z', lastAppointment:'2026-10-01T10:00:00Z' }],
  });
  assert.equal(analytics.totalBookings, 3);
  assert.equal(analytics.completed, 1);
  assert.equal(analytics.scheduled, 1);
  assert.equal(analytics.cancelled, 1);
  assert.equal(analytics.estimatedScheduledValue, 180);
  assert.equal(analytics.estimatedCompletedValue, 180);
  assert.equal(analytics.returningCustomers, 1);
  assert.equal(analytics.dueCustomers, 1);
});

test('calculates fitness capacity independently per occurrence', () => {
  const analytics = calculateAnalytics({
    now,
    appointments: [], customers: [], services: [],
    sessions: [
      { session_id:'s1', session_status:'scheduled', capacity:8, occupied_seats:5 },
      { session_id:'s2', session_status:'scheduled', capacity:6, occupied_seats:6 },
      { session_id:'s3', session_status:'scheduled', capacity:12, occupied_seats:4 },
    ],
  });
  assert.equal(analytics.fitness.remainingSeats, 11);
  assert.equal(analytics.fitness.fullSessions, 1);
  assert.equal(analytics.fitness.lowOccupancySessions, 1);
});

test('generates and prioritizes deterministic deduplicated recommendations', () => {
  const analytics = calculateAnalytics({ now, appointments:[{ id:'cancel-1', status:'cancelled', start_time:'2026-12-18T10:00:00Z' }], customers:[], services:[], sessions:[] });
  const recommendations = generateSmartRecommendations({
    analytics,
    appointments:[{ id:'cancel-1', status:'cancelled', start_time:'2026-12-18T10:00:00Z' }],
    customers:[], requests:[{ request_id:'r1', status:'open', service_id:'svc', expires_at:'2027-01-01T00:00:00Z' }], sessions:[], now,
  });
  assert.equal(recommendations.length, 2);
  assert.equal(recommendations[0].priority, 'high');
  assert.equal(new Set(recommendations.map(item=>item.type)).size, 2);
});

test('returns empty analytics honestly for no data', () => {
  const analytics = calculateAnalytics({ now, appointments:[], customers:[], services:[], sessions:[] });
  assert.equal(analytics.totalBookings, 0);
  assert.equal(analytics.estimatedScheduledValue, 0);
  assert.equal(analytics.fitness.remainingSeats, 0);
  assert.equal(analytics.popularServices.length, 0);
});
