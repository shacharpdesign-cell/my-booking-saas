import assert from 'node:assert/strict';
import test from 'node:test';
import { BUSINESS_STATUSES, isBusinessStatus, validateBusinessInvitation } from './platformAdmin.mjs';

test('normalizes and validates a business invitation payload', () => {
  assert.deepEqual(validateBusinessInvitation({
    ownerEmail: ' Owner@Example.com ',
    businessName: '  Studio North  ',
    slug: 'Studio-North',
    businessType: 'trainer',
  }), {
    ownerEmail: 'owner@example.com',
    businessName: 'Studio North',
    slug: 'studio-north',
    businessType: 'trainer',
  });
});

test('rejects invalid email, slug, business type, and name', () => {
  const valid = {
    ownerEmail: 'owner@example.com',
    businessName: 'Studio North',
    slug: 'studio-north',
    businessType: 'barber',
  };

  for (const patch of [
    { ownerEmail: 'not-an-email' },
    { businessName: 'x' },
    { slug: '../admin' },
    { businessType: 'gym' },
  ]) {
    assert.equal(validateBusinessInvitation({ ...valid, ...patch }), null);
  }
});

test('accepts only explicit activation states', () => {
  assert.equal(isBusinessStatus(BUSINESS_STATUSES.ACTIVE), true);
  assert.equal(isBusinessStatus(BUSINESS_STATUSES.SUSPENDED), true);
  assert.equal(isBusinessStatus('pending'), false);
  assert.equal(isBusinessStatus(undefined), false);
});