export function ilsToMinorUnits(amount) {
  if (!Number.isFinite(amount) || amount < 0) throw new Error('Invalid ILS amount');
  return Math.round(amount * 100);
}

export function minorUnitsToIls(amount) {
  if (!Number.isInteger(amount) || amount < 0) throw new Error('Invalid minor units');
  return amount / 100;
}

export function createLocalPaymentTestAdapter() {
  return {
    provider: 'local-test',
    async createPayment({ amountMinor, currency = 'ILS', reference }) {
      if (currency !== 'ILS' || !Number.isInteger(amountMinor) || amountMinor < 0 || !reference) throw new Error('Invalid test payment');
      return { status:'pending', providerPaymentId:`test-payment-${reference}`, amountMinor, currency };
    },
    async capturePayment(providerPaymentId) {
      return { status:'captured', providerPaymentId };
    },
    async refundPayment(providerPaymentId) {
      return { status:'refunded', providerPaymentId };
    },
  };
}

export function validateSubscriptionPlan(plan) {
  if (!plan || typeof plan.id !== 'string' || !plan.id) return false;
  if (!Number.isInteger(plan.priceMinor) || plan.priceMinor < 0) return false;
  if (!['ILS'].includes(plan.currency)) return false;
  if (!Array.isArray(plan.features)) return false;
  return true;
}
