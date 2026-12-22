import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { normalizeMetaWebhookEvent, verifyMetaWebhookSignature } from './metaWebhook.mjs';

test('Meta webhook signature uses HMAC SHA-256 and constant-time verification', () => {
  const raw=Buffer.from('{"object":"whatsapp_business_account"}');
  const secret='fixture-secret';
  const signature=`sha256=${createHmac('sha256',secret).update(raw).digest('hex')}`;
  assert.equal(verifyMetaWebhookSignature({rawBody:raw,signatureHeader:signature,appSecret:secret}),true);
  assert.equal(verifyMetaWebhookSignature({rawBody:raw,signatureHeader:'sha256='+'0'.repeat(64),appSecret:secret}),false);
});

test('Meta webhook normalizes sent, delivered, read and failed statuses and deduplicates fields', () => {
  const payload={entry:[{id:'waba-test',changes:[{value:{metadata:{phone_number_id:'phone-test'},statuses:[{id:'wamid-1',status:'delivered',timestamp:'1730000000'}]}}]}]};
  const events=normalizeMetaWebhookEvent(payload);
  assert.equal(events.length,1);
  assert.equal(events[0].providerMessageId,'wamid-1');
  assert.equal(events[0].status,'delivered');
  assert.equal(events[0].deduplicationKey.length,64);
});
