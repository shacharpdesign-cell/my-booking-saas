import assert from 'node:assert/strict';
import test from 'node:test';
import { exceptionBlocksSlot, validateAvailabilityException, validateBookingPolicy } from './availabilityPolicy.mjs';

test('validates split unavailable periods and vacation ranges', () => {
  assert.equal(validateAvailabilityException({ kind:'blocked_hours', startsOn:'2026-12-20', endsOn:'2026-12-20', startTime:'12:00', endTime:'14:00' }), null);
  assert.equal(validateAvailabilityException({ kind:'vacation', startsOn:'2026-12-24', endsOn:'2026-12-30' }), null);
  assert.equal(validateAvailabilityException({ kind:'blocked_hours', startsOn:'2026-12-20', startTime:'14:00', endTime:'12:00' }), 'INVALID_TIME_RANGE');
});

test('blocks full closures and only overlapping blocked-hour slots', () => {
  assert.equal(exceptionBlocksSlot({kind:'closed_day',startsOn:'2026-12-20',endsOn:'2026-12-20'}, '2026-12-20', 540, 600), true);
  assert.equal(exceptionBlocksSlot({kind:'blocked_hours',startsOn:'2026-12-20',endsOn:'2026-12-20',startTime:'12:00',endTime:'14:00'}, '2026-12-20', 660, 720), false);
  assert.equal(exceptionBlocksSlot({kind:'blocked_hours',startsOn:'2026-12-20',endsOn:'2026-12-20',startTime:'12:00',endTime:'14:00'}, '2026-12-20', 720, 780), true);
  assert.equal(exceptionBlocksSlot({kind:'blocked_hours',startsOn:'2026-12-20',endsOn:'2026-12-20',startTime:'12:00',endTime:'14:00'}, '2026-12-20', 780, 840), true);
});

test('validates booking lead, advance, buffer and reschedule policy', () => {
  assert.equal(validateBookingPolicy({ leadTimeMinutes:120, advanceBookingDays:90, bufferMinutes:15, rescheduleNoticeHours:24 }), null);
  assert.equal(validateBookingPolicy({ leadTimeMinutes:-1, advanceBookingDays:90, bufferMinutes:15, rescheduleNoticeHours:24 }), 'INVALID_LEAD_TIME');
});
