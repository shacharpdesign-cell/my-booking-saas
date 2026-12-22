import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeIsraeliPhone, buildWhatsAppUrl, buildBookingWhatsAppMessage } from './whatsapp.mjs';

test('normalizes Israeli mobile numbers', () => {
  assert.equal(normalizeIsraeliPhone('050-1234567'), '+972501234567');
  assert.equal(normalizeIsraeliPhone('+972 50 123 4567'), '+972501234567');
  assert.equal(normalizeIsraeliPhone('972501234567'), '+972501234567');
  assert.equal(normalizeIsraeliPhone('02-1234567'), null);
});

test('builds official wa.me URL with encoded Hebrew message', () => {
  const url = buildWhatsAppUrl('0501234567', 'שלום נועה');
  assert.match(url, /^https:\/\/wa\.me\/972501234567\?text=/);
  assert.ok(decodeURIComponent(url).includes('שלום נועה'));
});

test('builds a confirmation-only booking message', () => {
  const message = buildBookingWhatsAppMessage({
    businessName: 'Studio One', customerName: 'נועה', serviceName: 'Pilates',
    dateLabel: 'יום ראשון', timeLabel: '08:00', bookingUrl: 'https://example.test/offer/abc',
  });
  assert.match(message, /שלום נועה/);
  assert.match(message, /Studio One/);
  assert.match(message, /08:00/);
  assert.match(message, /אישור בלבד/);
});
