import test from 'node:test';
import assert from 'node:assert/strict';
import {
  dateKeyAtNoon,
  formatJerusalemDate,
  formatJerusalemTime,
  jerusalemDateKey,
  shiftDateKey,
  weekStarting,
} from './panelDateFormatting.mjs';

 test('owner date helpers return safe fallbacks for missing and malformed values', () => {
  for (const value of [null, undefined, '', 'not-a-date', '2026-99-99']) {
    assert.equal(formatJerusalemDate(value), '');
    assert.equal(formatJerusalemTime(value), '');
  }
  assert.equal(dateKeyAtNoon(null), null);
  assert.equal(dateKeyAtNoon('not-a-date'), null);
  assert.equal(jerusalemDateKey(null), '');
  assert.equal(jerusalemDateKey('not-a-date'), '');
  assert.equal(shiftDateKey('', 1), '');
  assert.equal(weekStarting('not-a-date'), '');
});

test('owner date helpers preserve valid date keys and Jerusalem instant conversion', () => {
  assert.equal(jerusalemDateKey('2026-12-28T22:30:00Z'), '2026-12-29');
  assert.equal(jerusalemDateKey('2026-12-28T21:30:00Z'), '2026-12-28');
  assert.equal(shiftDateKey('2026-12-28', 1), '2026-12-29');
  assert.equal(formatJerusalemDate('2026-12-28', { day: 'numeric', month: 'long', year: 'numeric' }).length > 0, true);
  assert.equal(formatJerusalemTime('2026-12-28T09:00:00Z'), '11:00');
});
