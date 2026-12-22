import test from 'node:test';
import assert from 'node:assert/strict';
import {
  buildManualPaymentCorrection,
  classifySubscriptionForDashboard,
  normalizeBillingPeriod,
  reconcileProviderEvent,
  verifyWebhookEventNotDuplicate,
} from './billingDomain.mjs';

test('billing periods and minor units are exact', () => {
  assert.equal(normalizeBillingPeriod('2026-12'), '2026-12');
  assert.equal(normalizeBillingPeriod('2026-13'), null);
  assert.throws(() => buildManualPaymentCorrection({ profileId:'bad', amountMinor:100, currency:'ILS', period:'2026-12', note:'Bank transfer', actorId:'bad' }));
});

test('subscription dashboard separates trial active due and failed states', () => {
  assert.equal(classifySubscriptionForDashboard({ status:'trial' }), 'trial');
  assert.equal(classifySubscriptionForDashboard({ status:'active' }), 'active');
  assert.equal(classifySubscriptionForDashboard({ status:'past_due' }), 'awaiting_payment');
  assert.equal(classifySubscriptionForDashboard({ status:'cancelled' }), 'cancelled');
});

test('provider events verify success independently and never infer it from browser return', () => {
  assert.equal(reconcileProviderEvent('pending', 'payment/received'), 'verified');
  assert.equal(reconcileProviderEvent('pending', 'payment/failed'), 'failed');
  assert.equal(reconcileProviderEvent('verified', 'document/created'), 'verified');
});

test('duplicate webhook delivery IDs are detected', () => {
  assert.equal(verifyWebhookEventNotDuplicate([{ providerDeliveryId:'delivery-1' }], 'delivery-1'), true);
  assert.equal(verifyWebhookEventNotDuplicate([{ providerDeliveryId:'delivery-1' }], 'delivery-2'), false);
});
