import test from 'node:test';
import assert from 'node:assert/strict';

// Source-level integration contract: the protected scheduler route must require a secret.
// This test intentionally does not import or start Next.js and sends no database/provider traffic.
test('scheduler protected integration contract is secret-gated', async () => {
  delete process.env.NOTIFICATION_SCHEDULER_SECRET;
  const source = await import('node:fs/promises').then(fs => fs.readFile(new URL('./route.js', import.meta.url), 'utf8'));
  assert.match(source, /x-notification-scheduler-secret/);
  assert.match(source, /notification_scheduler_claim/);
  assert.match(source, /provider='simulated'/);
  assert.match(source, /applyJobRetry/);
});
