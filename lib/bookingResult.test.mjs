import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { bookingResultStatus } from './bookingResult.mjs';

test('booking result status distinguishes client failures from service failures', () => {
  assert.equal(bookingResultStatus('BOOKED'), 201);
  assert.equal(bookingResultStatus('SLOT_CONFLICT'), 409);
  for (const result of [
    'INVALID_CUSTOMER', 'INVALID_PHONE', 'INVALID_LOCAL_DATE',
    'INVALID_START', 'BUSINESS_NOT_FOUND', 'SERVICE_NOT_FOUND',
    'SERVICE_INACTIVE', 'OUTSIDE_HOURS', 'OFF_GRID', 'PAST_APPOINTMENT',
  ]) assert.equal(bookingResultStatus(result), 400, result);
  for (const result of ['PILOT_CLOSED', 'INTERNAL_ERROR', 'UNKNOWN', null, undefined]) {
    assert.equal(bookingResultStatus(result), 503, String(result));
  }
});
