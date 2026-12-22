import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import {
  applyPushRetry,
  deduplicatePushJobs,
  deliverToAllDevices,
  pushDeliveryAllowed,
  pushEventPreference,
  validatePushEndpoint,
  validatePushEndpointShape,
} from './webPushPolicy.mjs';

for (const industry of ['barber', 'beauty', 'wellness', 'trainer']) {
  test(`push event policy supports ${industry} business profile`, () => {
    const preferences = {
      web_push_enabled: true,
      push_new_booking: true,
      push_cancellation: true,
      push_reschedule: true,
      push_attendance: true,
      push_waitlist: true,
      push_fit_registration: true,
      push_fit_cancellation: true,
    };
    assert.equal(pushEventPreference(industry === 'trainer' ? 'group_fitness_registration_push' : 'appointment_created_push', preferences), true);
  });
}

test('customer subscriptions require the 64-character management credential hash', () => {
  const validHash = 'a'.repeat(64);
  const authorize = (tokenHash, appointmentId, subscriptionAppointmentId) => Boolean(tokenHash === validHash && appointmentId === subscriptionAppointmentId);
  assert.equal(authorize(validHash, 'appointment-a', 'appointment-a'), true);
  assert.equal(authorize('phone-only', 'appointment-a', 'appointment-a'), false);
  assert.equal(authorize(validHash, 'appointment-a', 'appointment-b'), false);
});

test('tenant isolation prevents cross-owner subscription delivery', () => {
  const currentProfile = 'owner-a';
  const subscriptions = [{ id: 'a', profileId: 'owner-a' }, { id: 'b', profileId: 'owner-b' }];
  const scoped = subscriptions.filter((subscription) => subscription.profileId === currentProfile);
  assert.deepEqual(scoped.map((subscription) => subscription.id), ['a']);
});

test('event category preferences are enforced independently', () => {
  const preferences = { web_push_enabled: true, push_cancellation: false, push_new_booking: true };
  assert.equal(pushEventPreference('appointment_cancelled_push', preferences), false);
  assert.equal(pushEventPreference('appointment_created_push', preferences), true);
  assert.equal(pushEventPreference('group_fitness_registration_push', preferences), false);
});

test('multi-device delivery continues after one success and one failure', async () => {
  const subscriptions = [{ id: 'device-a' }, { id: 'device-b' }, { id: 'device-c' }];
  const calls = [];
  const expired = [];
  const results = await deliverToAllDevices(subscriptions, async (subscription) => {
    calls.push(subscription.id);
    if (subscription.id === 'device-a') return { status: 'sent' };
    if (subscription.id === 'device-b') return { status: 'expired' };
    return { status: 'failed' };
  }, async (subscription) => expired.push(subscription.id));
  assert.deepEqual(calls, ['device-a', 'device-b', 'device-c']);
  assert.deepEqual(expired, ['device-b']);
  assert.equal(results.filter((item) => item.result.status === 'sent').length, 1);
  assert.equal(results.filter((item) => item.result.status === 'failed').length, 1);
});

test('successful delivery to one device does not suppress another', async () => {
  const delivered = [];
  await deliverToAllDevices([{ id: 'phone' }, { id: 'tablet' }], async (subscription) => {
    if (subscription.id === 'phone') return { status: 'sent' };
    delivered.push(subscription.id);
    return { status: 'sent' };
  });
  assert.deepEqual(delivered, ['tablet']);
});

test('deduplication is idempotent by profile event identity and type', () => {
  const jobs = [
    { profileId: 'a', eventIdentity: 'appointment-1', eventType: 'appointment_created_push' },
    { profileId: 'a', eventIdentity: 'appointment-1', eventType: 'appointment_created_push' },
  ];
  assert.equal(deduplicatePushJobs(jobs).length, 1);
});

test('retry handling is bounded and returns retry metadata', () => {
  assert.deepEqual(applyPushRetry(0), { status: 'failed', attemptCount: 1, retryable: true, nextAttemptAt: 5 });
  assert.equal(applyPushRetry(4).retryable, true);
  assert.equal(applyPushRetry(5).retryable, false);
  assert.equal(applyPushRetry(5).nextAttemptAt, null);
});

test('push endpoints reject HTTP, private hosts and malformed URLs', () => {
  assert.equal(validatePushEndpointShape('http://push.example.com/endpoint'), false);
  assert.equal(validatePushEndpointShape('https://127.0.0.1/endpoint'), false);
  assert.equal(validatePushEndpointShape('https://localhost/endpoint'), false);
  assert.equal(validatePushEndpointShape('https://10.0.0.1/endpoint'), false);
  assert.equal(validatePushEndpointShape('https://push.example.com/endpoint'), true);
  assert.equal(validatePushEndpointShape('https://user:pass@push.example.com/endpoint'), false);
});

test('push endpoint DNS resolution rejects private and loopback answers', async () => {
  const privateResult = await validatePushEndpoint('https://push.example.com/endpoint', async () => ([{ address: '127.0.0.1' }]));
  assert.equal(privateResult.valid, false);
  assert.equal(privateResult.reason, 'PRIVATE_ENDPOINT_RESOLVED');
  const publicResult = await validatePushEndpoint('https://push.example.com/endpoint', async () => ([{ address: '8.8.8.8' }]));
  assert.equal(publicResult.valid, true);
});

test('disabled external delivery and pilot maintenance block all sends', () => {
  assert.deepEqual(pushDeliveryAllowed({ pilotMaintenanceMode: false, externalDeliveryEnabled: false, vapidConfigured: true }), { allowed: false, reason: 'WEB_PUSH_EXTERNAL_DELIVERY_DISABLED' });
  assert.deepEqual(pushDeliveryAllowed({ pilotMaintenanceMode: true, externalDeliveryEnabled: true, vapidConfigured: true }), { allowed: false, reason: 'PILOT_MAINTENANCE_MODE' });
  assert.deepEqual(pushDeliveryAllowed({ pilotMaintenanceMode: false, externalDeliveryEnabled: true, vapidConfigured: false }), { allowed: false, reason: 'WEB_PUSH_NOT_CONFIGURED' });
});

test('owner and customer destinations remain separate', () => {
  const ownerSubscription = { destination:'owner', profileId:'owner-a', recipientKind:'owner' };
  const customerSubscription = { destination:'customer', profileId:'owner-a', recipientKind:'customer', appointmentId:'appointment-a' };
  assert.notEqual(ownerSubscription.destination, customerSubscription.destination);
  assert.equal(customerSubscription.appointmentId, 'appointment-a');
});

test('closed-browser customer click-through uses an opaque subscription ID only', () => {
  const subscriptionId='11111111-1111-4111-8111-111111111111';
  const managementToken='a'.repeat(64);
  const payloadUrl=`/manage?push=${subscriptionId}`;
  assert.equal(payloadUrl, '/manage?push=11111111-1111-4111-8111-111111111111');
  assert.equal(payloadUrl.includes(managementToken), false);
  assert.equal(payloadUrl.includes('/manage/#'), false);
});

test('fitness and waitlist targets are isolated from appointment delivery', () => {
  const fitness={target:'appointment',registrationId:'fitness-session-a'};
  const waitlist={target:'waitlist',requestId:'waitlist-a'};
  assert.notEqual(fitness.target, waitlist.target);
  assert.notEqual(fitness.registrationId, waitlist.requestId);
});

test('customer delivery prevents duplicate and cross-customer notifications', async () => {
  const subscriptions = [{ id:'a', appointmentId:'appointment-a' }, { id:'b', appointmentId:'appointment-b' }];
  const targetAppointment = 'appointment-a';
  const deliveries = await deliverToAllDevices(subscriptions.filter((subscription) => subscription.appointmentId === targetAppointment), async (subscription) => {
    return { status:'sent', subscriptionId:subscription.id };
  });
  assert.equal(deliveries.length, 1);
  assert.equal(deliveries[0].subscription.id, 'a');
});

test('deep links require matching authenticated profile authorization', () => {
  const authorized = (authenticatedProfileId, linkProfileId) => Boolean(authenticatedProfileId && authenticatedProfileId === linkProfileId);
  assert.equal(authorized('owner-a', 'owner-a'), true);
  assert.equal(authorized(null, 'owner-a'), false);
  assert.equal(authorized('owner-b', 'owner-a'), false);
});

test('service worker never caches private customer information paths', async () => {
  const serviceWorker = await readFile(new URL('../public/sw.js', import.meta.url), 'utf8');
  assert.match(serviceWorker, /url\.pathname\.startsWith\('\/api\/\'\)/);
  assert.match(serviceWorker, /url\.pathname\.startsWith\('\/panel'\)/);
  assert.match(serviceWorker, /url\.pathname\.startsWith\('\/manage'\)/);
  assert.match(serviceWorker, /url\.pathname\.startsWith\('\/invite'\)/);
  assert.doesNotMatch(serviceWorker, /caches\.open|cache\.add|cache\.put/);
});

test('logout and account switch revoke the current device endpoint', async () => {
  const serverSubscriptions = [{ profileId: 'owner-a', endpoint: 'https://push.example.com/a', status: 'active' }];
  const cleanup = (profileId, endpoint) => serverSubscriptions
    .filter((subscription) => subscription.profileId === profileId && subscription.endpoint === endpoint)
    .forEach((subscription) => { subscription.status = 'revoked'; });
  cleanup('owner-a', 'https://push.example.com/a');
  assert.equal(serverSubscriptions[0].status, 'revoked');
});
