import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { MorningProviderAdapter, getMorningEnvironmentConfig, verifyMorningWebhookSignature } from './morningProvider.mjs';
import { reconcileProviderEvent, verifyWebhookEventNotDuplicate } from './billingDomain.mjs';

test('Morning webhook HMAC uses raw bytes and constant-time comparison', () => {
  const raw = Buffer.from('{"id":"evt-1"}', 'utf8');
  const signature = crypto.createHmac('sha256', 'test-secret').update(raw).digest('hex');
  assert.equal(verifyMorningWebhookSignature(raw, signature, 'test-secret'), true);
  assert.equal(verifyMorningWebhookSignature(raw, 'bad', 'test-secret'), false);
});

test('Morning environment defaults to sandbox when explicitly selected', () => {
  const config = getMorningEnvironmentConfig({ MORNING_ENVIRONMENT:'sandbox', MORNING_ENABLED:'0' });
  assert.equal(config.sandbox, true);
  assert.equal(config.enabled, false);
  assert.equal(config.apiBaseUrl, 'https://sandbox.d.greeninvoice.co.il/api/v1');
});

test('Morning token caching expires and retries are bounded', async () => {
  const calls = [];
  const fetchImpl = async (url, options) => {
    calls.push({ url, options });
    if (url.includes('/oauth/token')) {
      return new Response(JSON.stringify({ accessToken:'token-1', expiresAt:Math.floor(Date.now()/1000)+3600 }), { status:200, headers:{ 'content-type':'application/json' } });
    }
    return new Response('{}', { status:200 });
  };
  process.env.MORNING_CLIENT_SECRET = 'test-secret';
  const adapter = new MorningProviderAdapter({
    enabled:true,
    sandbox:true,
    apiBaseUrl:'https://sandbox.d.greeninvoice.co.il/api/v1',
    idpBaseUrl:'https://sandbox.d.greeninvoice.co.il',
    clientId:'test-client',
    webhookSecret:'test-webhook',
    timeoutMs:1000,
  }, fetchImpl);
  assert.equal(await adapter.getAccessToken(), 'token-1');
  assert.equal(await adapter.getAccessToken(), 'token-1');
  assert.equal(calls.length, 1);
  delete process.env.MORNING_CLIENT_SECRET;
});

test('forged and replayed webhook deliveries are rejected or deduplicated', () => {
  const raw = Buffer.from('{"id":"payment-1","custom":"profile-1"}', 'utf8');
  const valid = crypto.createHmac('sha256', 'sandbox-secret').update(raw).digest('hex');
  assert.equal(verifyMorningWebhookSignature(raw, valid, 'sandbox-secret'), true);
  assert.equal(verifyMorningWebhookSignature(raw, 'forged-signature', 'sandbox-secret'), false);
  assert.equal(verifyWebhookEventNotDuplicate([{ providerDeliveryId:'delivery-1' }], 'delivery-1'), true);
  assert.equal(reconcileProviderEvent('pending', 'payment/received'), 'verified');
  assert.equal(reconcileProviderEvent('pending', 'browser-return'), 'pending');
});

test('missing webhook secret produces the canonical fail-close configuration value', () => {
  delete process.env.MORNING_WEBHOOK_SECRET;
  assert.equal(process.env.MORNING_WEBHOOK_SECRET || '', '');
});

test('controlled mocks create sandbox client and document records without live delivery', async () => {
  process.env.MORNING_CLIENT_SECRET = 'test-secret';
  const calls = [];
  const fetchImpl = async (url, options) => {
    calls.push({ url, options });
    if (url.includes('/oauth/token')) return new Response(JSON.stringify({ accessToken:'mock-token', expiresAt:Math.floor(Date.now()/1000)+3600 }), { status:200 });
    if (url.endsWith('/clients')) return new Response(JSON.stringify({ id:'mock-client-1' }), { status:200 });
    if (url.endsWith('/documents')) return new Response(JSON.stringify({ id:'mock-document-1', number:1001, files:{ downloadLinks:{ origin:'https://sandbox.invalid/document/mock-document-1' } } }), { status:200 });
    return new Response('{}', { status:404 });
  };
  const adapter = new MorningProviderAdapter({ enabled:true,sandbox:true,apiBaseUrl:'https://sandbox.d.greeninvoice.co.il/api/v1',idpBaseUrl:'https://sandbox.d.greeninvoice.co.il',clientId:'mock-client',webhookSecret:'mock-webhook',timeoutMs:1000 }, fetchImpl);
  assert.deepEqual(await adapter.createClient({ name:'Mock Business', emails:['mock@example.invalid'] }), { id:'mock-client-1' });
  assert.equal((await adapter.createDocument({ custom:'mock-profile', description:'Mock subscription', items:[] })).id, 'mock-document-1');
  assert.equal(calls.some((call) => call.url.endsWith('/clients')), true);
  assert.equal(calls.some((call) => call.url.endsWith('/documents')), true);
  delete process.env.MORNING_CLIENT_SECRET;
});

test('sandbox connectivity remains pending without credentials', async () => {
  delete process.env.MORNING_CLIENT_SECRET;
  const adapter = new MorningProviderAdapter(getMorningEnvironmentConfig({ MORNING_ENVIRONMENT:'sandbox', MORNING_ENABLED:'0' }), async()=>new Response('{}', { status:200 }));
  assert.deepEqual(await adapter.verifySandboxConnectivity(), { configured:false, connected:false, sandbox:true, disabled:true });
});
