import assert from 'node:assert/strict';
import test from 'node:test';
import { getTrustedClientIp } from './trustedClientIp.mjs';

test('fails closed outside a verified Vercel runtime', () => {
  const headers = new Headers({
    'x-real-ip': '198.51.100.10',
    'x-forwarded-for': '198.51.100.11',
  });

  assert.equal(getTrustedClientIp(headers, false), null);
  assert.equal(getTrustedClientIp(headers, undefined), null);
});

test('accepts Vercel forwarded client IP and ignores x-real-ip', () => {
  const headers = new Headers({
    'x-forwarded-for': '198.51.100.15',
    'x-real-ip': '203.0.113.200',
  });

  assert.equal(getTrustedClientIp(headers, true), '198.51.100.15');
});

test('rejects missing, invalid, or comma-separated forwarded IP values', () => {
  for (const address of [null, '', 'not-an-ip', '198.51.100.1, 203.0.113.2']) {
    const headers = new Headers();
    if (address !== null) headers.set('x-forwarded-for', address);
    assert.equal(getTrustedClientIp(headers, true), null);
  }
});
