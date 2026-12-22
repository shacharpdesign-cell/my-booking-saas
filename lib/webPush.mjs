import { sendNotification, setVapidDetails } from 'web-push';
import { pushDeliveryAllowed, validatePushEndpoint } from './webPushPolicy.mjs';

export function getVapidPublicKey() {
  return process.env.VAPID_PUBLIC_KEY || '';
}

export function isWebPushConfigured() {
  return Boolean(
    process.env.VAPID_PUBLIC_KEY
    && process.env.VAPID_PRIVATE_KEY
    && process.env.VAPID_SUBJECT,
  );
}

export function configureWebPush() {
  if (!isWebPushConfigured()) return false;
  setVapidDetails(
    process.env.VAPID_SUBJECT,
    process.env.VAPID_PUBLIC_KEY,
    process.env.VAPID_PRIVATE_KEY,
  );
  return true;
}

export async function sendWebPush(subscription, payload, ttl = 300) {
  const gate = pushDeliveryAllowed({
    pilotMaintenanceMode: process.env.PILOT_MAINTENANCE_MODE,
    externalDeliveryEnabled: process.env.WEB_PUSH_EXTERNAL_DELIVERY_ENABLED,
    vapidConfigured: isWebPushConfigured(),
  });
  if (!gate.allowed) return { status: 'disabled', error: gate.reason };

  const endpointCheck = await validatePushEndpoint(subscription?.endpoint);
  if (!endpointCheck.valid) return { status: 'failed', error: endpointCheck.reason };

  if (!configureWebPush()) {
    return { status: 'disabled', error: 'WEB_PUSH_NOT_CONFIGURED' };
  }
  try {
    await sendNotification(subscription, JSON.stringify(payload), {
      TTL: ttl,
      urgency: 'normal',
      topic: payload.tag || 'mybooking',
    });
    return { status: 'sent' };
  } catch (error) {
    const statusCode = error?.statusCode || null;
    if (statusCode === 404 || statusCode === 410) {
      return { status: 'expired', statusCode, error: 'SUBSCRIPTION_EXPIRED' };
    }
    return { status: 'failed', statusCode, error: String(error?.body || error?.message || 'WEB_PUSH_FAILED').slice(0, 500) };
  }
}
