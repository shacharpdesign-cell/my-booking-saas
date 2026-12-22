export const BILLING_SUBSCRIPTION_STATUSES = Object.freeze([
  'trial', 'active', 'past_due', 'cancelled', 'suspended', 'disabled',
]);

export const BILLING_PAYMENT_STATUSES = Object.freeze([
  'pending', 'verified', 'failed', 'cancelled', 'refunded', 'ambiguous',
]);

export const BILLING_PAYMENT_TYPES = Object.freeze([
  'initial', 'renewal', 'manual_correction', 'refund',
]);

export function validateBillingMoney(amountMinor, currency = 'ILS') {
  return Number.isInteger(amountMinor)
    && amountMinor >= 0
    && typeof currency === 'string'
    && /^[A-Z]{3}$/.test(currency);
}

export function normalizeBillingPeriod(value) {
  if (typeof value !== 'string') return null;
  const match = /^\d{4}-\d{2}$/.exec(value.trim());
  if (!match) return null;
  const [year, month] = value.split('-').map(Number);
  if (year < 2020 || year > 2100 || month < 1 || month > 12) return null;
  return value;
}

export function classifySubscriptionForDashboard(subscription) {
  if (!subscription) return 'disabled';
  if (subscription.status === 'trial') return 'trial';
  if (subscription.status === 'active') return 'active';
  if (subscription.status === 'past_due') return 'awaiting_payment';
  if (subscription.status === 'cancelled' || subscription.status === 'suspended') return subscription.status;
  return 'disabled';
}

export function reconcileProviderEvent(existingStatus, eventType) {
  if (eventType === 'payment/received') {
    return existingStatus === 'verified' ? 'verified' : 'verified';
  }
  if (eventType === 'payment/failed') return 'failed';
  if (eventType === 'document/created') return existingStatus || 'pending';
  return existingStatus || 'pending';
}

export function buildManualPaymentCorrection({ profileId, amountMinor, currency, period, note, actorId }) {
  if (!/^[-0-9a-f]{36}$/i.test(profileId || '') || !/^[-0-9a-f]{36}$/i.test(actorId || '')) {
    throw new Error('Invalid billing actor');
  }
  if (!validateBillingMoney(amountMinor, currency)) throw new Error('Invalid billing amount');
  if (!normalizeBillingPeriod(period)) throw new Error('Invalid billing period');
  if (typeof note !== 'string' || note.trim().length < 3 || note.length > 1000) {
    throw new Error('A manual payment correction requires a note');
  }
  return {
    profileId,
    amountMinor,
    currency,
    period,
    note: note.trim(),
    actorId,
  };
}

export function verifyWebhookEventNotDuplicate(events, deliveryId) {
  if (typeof deliveryId !== 'string' || !deliveryId) return false;
  return events.some((event) => event.providerDeliveryId === deliveryId);
}
