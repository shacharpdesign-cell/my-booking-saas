import assert from 'node:assert/strict';
import test from 'node:test';
import { NOTIFICATION_EVENTS, createLocalTestNotification, sendLocalTestNotification } from './notificationAdapters.mjs';

test('creates and delivers a local Hebrew test notification once', async () => {
  const notification = createLocalTestNotification({ event:NOTIFICATION_EVENTS.CONFIRMATION, recipient:'customer@example.test', data:{businessName:'Studio North',dateLabel:'יום שני 20 בדצמבר',timeLabel:'10:00'}, idempotencyKey:'confirm-1' });
  assert.equal(notification.provider, 'local-test');
  assert.equal(notification.status, 'queued');
  assert.match(notification.body, /ההזמנה אושרה/);
  const delivered = await sendLocalTestNotification(notification);
  assert.equal(delivered.status, 'delivered');
  assert.match(delivered.providerMessageId, /^test-/);
});
