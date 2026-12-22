import { lookup } from 'node:dns/promises';

export function pushDeliveryAllowed({ pilotMaintenanceMode, externalDeliveryEnabled, vapidConfigured }) {
  if (pilotMaintenanceMode === true || String(pilotMaintenanceMode) === 'true') {
    return { allowed: false, reason: 'PILOT_MAINTENANCE_MODE' };
  }
  if (externalDeliveryEnabled !== true && String(externalDeliveryEnabled) !== 'true') {
    return { allowed: false, reason: 'WEB_PUSH_EXTERNAL_DELIVERY_DISABLED' };
  }
  if (!vapidConfigured) return { allowed: false, reason: 'WEB_PUSH_NOT_CONFIGURED' };
  return { allowed: true, reason: 'ALLOWED' };
}

function isPrivateIp(address) {
  const value = String(address).toLowerCase();
  if (value === '::1' || value === '0:0:0:0:0:0:0:1') return true;
  if (value.startsWith('fc') || value.startsWith('fd') || value.startsWith('fe80:')) return true;
  const match = /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$/.exec(value);
  if (!match) return false;
  const octets = match.slice(1).map(Number);
  if (octets.some((octet) => octet > 255)) return false;
  return octets[0] === 10
    || (octets[0] === 127)
    || (octets[0] === 169 && octets[1] === 254)
    || (octets[0] === 172 && octets[1] >= 16 && octets[1] <= 31)
    || (octets[0] === 192 && octets[1] === 168)
    || (octets[0] === 0);
}

export function validatePushEndpointShape(value) {
  if (typeof value !== 'string' || value.length > 2048) return false;
  try {
    const url = new URL(value);
    if (url.protocol !== 'https:' || url.username || url.password) return false;
    const host = url.hostname.toLowerCase().replace(/\.$/, '');
    if (!host || host === 'localhost' || host.endsWith('.localhost') || host.endsWith('.local')) return false;
    if (isPrivateIp(host)) return false;
    return true;
  } catch {
    return false;
  }
}

export async function validatePushEndpoint(value, resolve = lookup) {
  if (!validatePushEndpointShape(value)) return { valid: false, reason: 'INVALID_ENDPOINT_SHAPE' };
  const host = new URL(value).hostname;
  try {
    const addresses = await resolve(host, { all: true });
    if (!addresses?.length) return { valid: false, reason: 'ENDPOINT_DNS_EMPTY' };
    if (addresses.some((address) => isPrivateIp(address.address || address))) {
      return { valid: false, reason: 'PRIVATE_ENDPOINT_RESOLVED' };
    }
    return { valid: true, reason: 'ALLOWED' };
  } catch {
    return { valid: false, reason: 'ENDPOINT_DNS_FAILED' };
  }
}

export function pushEventPreference(eventType, preferences) {
  const map = {
    appointment_created_push: 'push_new_booking',
    appointment_cancelled_push: 'push_cancellation',
    appointment_rescheduled_push: 'push_reschedule',
    appointment_attendance_push: 'push_attendance',
    waitlist_request_push: 'push_waitlist',
    group_fitness_registration_push: 'push_fit_registration',
    group_fitness_cancellation_push: 'push_fit_cancellation',
  };
  const key = map[eventType];
  return Boolean(key && preferences?.web_push_enabled === true && preferences[key] === true);
}

export function deduplicatePushJobs(jobs) {
  const seen = new Set();
  return jobs.filter((job) => {
    const key = `${job.profileId}:${job.eventIdentity}:${job.eventType}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

export async function deliverToAllDevices(subscriptions, deliver, onExpired) {
  const results = [];
  for (const subscription of subscriptions) {
    const result = await deliver(subscription);
    results.push({ subscription, result });
    if (result.status === 'expired' && onExpired) await onExpired(subscription);
  }
  return results;
}

export function applyPushRetry(attemptCount) {
  const normalized = Math.max(0, Number(attemptCount) || 0);
  if (normalized >= 5) return { status: 'failed', attemptCount: normalized + 1, retryable: false, nextAttemptAt: null };
  const delaySeconds = Math.min(30, 5 * (2 ** normalized));
  return { status: 'failed', attemptCount: normalized + 1, retryable: true, nextAttemptAt: delaySeconds };
}
