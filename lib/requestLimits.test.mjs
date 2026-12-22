import test from 'node:test';
import assert from 'node:assert/strict';
import { hasOversizedContentLength, readMutationJson, MAX_MUTATION_JSON_BYTES } from './requestLimits.mjs';

test('rejects oversized or malformed content-length values', () => {
  assert.equal(hasOversizedContentLength(new Request('http://localhost/api', { headers: { 'content-length': String(MAX_MUTATION_JSON_BYTES + 1) } })), true);
  assert.equal(hasOversizedContentLength(new Request('http://localhost/api', { headers: { 'content-length': 'invalid' } })), true);
  assert.equal(hasOversizedContentLength(new Request('http://localhost/api', { headers: { 'content-length': String(MAX_MUTATION_JSON_BYTES) } })), false);
  assert.equal(hasOversizedContentLength(new Request('http://localhost/api')), false);
});

test('reads and validates JSON byte length even without content-length', async () => {
  const oversized = '{"value":"' + 'x'.repeat(MAX_MUTATION_JSON_BYTES) + '"}';
  const result = await readMutationJson(new Request('http://localhost/api', { method:'POST', body:oversized }));
  assert.equal(result.error, 'payload-too-large');

  const valid = await readMutationJson(new Request('http://localhost/api', { method:'POST', body:'{"value":true}' }));
  assert.deepEqual(valid.body, { value:true });
});
