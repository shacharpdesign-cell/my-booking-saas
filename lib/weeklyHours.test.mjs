import assert from 'node:assert/strict';
import test from 'node:test';
import { createWeeklyHoursDraft, isValidWeeklyHours } from './weeklyHours.mjs';

test('accepts closed and valid minute-accurate weekly schedules', () => {
  assert.equal(isValidWeeklyHours(null), true);
  assert.equal(isValidWeeklyHours({}), true);
  assert.equal(isValidWeeklyHours({
    0: { is_open: true, start: '08:15', end: '17:45' },
    6: { is_open: false },
  }), true);
});

test('accepts multiple ordered intervals and preserves a legacy single interval', () => {
  assert.equal(isValidWeeklyHours({
    0: { is_open: true, intervals: [{ start: '09:00', end: '13:00' }, { start: '14:00', end: '18:00' }] },
    1: { is_open: true, start: '09:00', end: '18:00' },
  }), true);
});

test('rejects malformed weekly schedule shapes and intervals', () => {
  for (const value of [
    [],
    { 7: { is_open: false } },
    { 1: [] },
    { 1: { is_open: 'true' } },
    { 1: { is_open: true, start: '09:00' } },
    { 1: { is_open: true, start: '17:00', end: '09:00' } },
    { 0: { is_open: true, intervals: [{ start: '09:00', end: '13:00' }, { start: '12:30', end: '18:00' }] } },
    { 0: { is_open: true, intervals: [{ start: '14:00', end: '18:00' }, { start: '09:00', end: '13:00' }] } },
    { 1: { is_open: false, start: '24:00', end: '25:00' } },
  ]) {
    assert.equal(isValidWeeklyHours(value), false);
  }
});

test('creates seven editable days while preserving valid fields', () => {
  const draft = createWeeklyHoursDraft({
    0: { is_open: true, start: '08:15', end: '17:45', future_field: 'preserved' },
    2: null,
  });

  assert.equal(Object.keys(draft).length, 7);
  assert.deepEqual(draft['0'], {
    is_open: true,
    start: '08:15',
    end: '17:45',
    future_field: 'preserved',
    intervals: [{ start: '08:15', end: '17:45' }],
  });
  assert.deepEqual(draft['2'], { is_open: false, start: '09:00', end: '17:00', intervals: [] });
  assert.deepEqual(draft['6'], { is_open: false, start: '09:00', end: '17:00', intervals: [] });
  assert.equal(createWeeklyHoursDraft({ 0: { is_open: true, start: 'bad', end: '17:00' } }), null);
});
