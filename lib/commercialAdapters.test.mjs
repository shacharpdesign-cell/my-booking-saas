import assert from 'node:assert/strict';
import test from 'node:test';
import { createLocalPaymentTestAdapter, ilsToMinorUnits, minorUnitsToIls, validateSubscriptionPlan } from './commercialAdapters.mjs';

test('uses integer ILS minor units and local payment adapter', async () => {
  assert.equal(ilsToMinorUnits(180.25), 18025);
  assert.equal(minorUnitsToIls(18025), 180.25);
  const adapter = createLocalPaymentTestAdapter();
  const payment = await adapter.createPayment({ amountMinor:18025, reference:'booking-1' });
  assert.equal(payment.status, 'pending');
  assert.equal((await adapter.capturePayment(payment.providerPaymentId)).status, 'captured');
  assert.equal((await adapter.refundPayment(payment.providerPaymentId)).status, 'refunded');
});

test('validates disabled subscription foundation data', () => {
  assert.equal(validateSubscriptionPlan({id:'pilot',currency:'ILS',priceMinor:0,features:['demo']}), true);
  assert.equal(validateSubscriptionPlan({id:'pilot',currency:'USD',priceMinor:100,features:[]}), false);
});
