import test from 'node:test';
import assert from 'node:assert/strict';
import { buildSalesInquiryMessage, buildWhatsAppUrl, WHATSAPP_PHONE } from './whatsapp.mjs';

test('builds the authorized WhatsApp destination', () => {
  assert.equal(WHATSAPP_PHONE, '972545810415');
  const url = buildWhatsAppUrl(buildSalesInquiryMessage({ businessName: 'Studio & Spa', industry: 'beauty' }));
  assert.match(url, /^https:\/\/wa\.me\/972545810415\?text=/);
  assert.match(url, /Studio%20%26%20Spa/);
  assert.match(url, /%D7%99%D7%95%D7%A4%D7%99/);
});

test('trims unsafe-length input and safely encodes inquiry text', () => {
  const message = buildSalesInquiryMessage({ businessName: 'A'.repeat(500), industry: 'fit' });
  assert.ok(message.includes('A'.repeat(120)));
  assert.ok(!message.includes('A'.repeat(121)));
  const url = buildWhatsAppUrl(`${message}\nקישור: https://example.test/?x=1&y=2`);
  assert.ok(url.includes('%26'));
  assert.ok(url.includes('%3F'));
});
