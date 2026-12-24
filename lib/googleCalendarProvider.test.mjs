import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { encryptGoogleToken,decryptGoogleToken,createGoogleOAuthState,validateGoogleOAuthState,buildConflictDecision } from './googleCalendarProvider.mjs';

test('Google refresh token round-trips through AES-GCM server encryption',()=>{
  const key=crypto.randomBytes(32).toString('hex');
  const encrypted=encryptGoogleToken('mock-refresh-token',key);
  assert.equal(decryptGoogleToken(encrypted.ciphertext,key),'mock-refresh-token');
});

test('OAuth state is profile-bound and Google busy periods block conflicts',()=>{
  const state=createGoogleOAuthState('d3000000-0000-4000-8000-000000000001');
  assert.equal(validateGoogleOAuthState(state,'d3000000-0000-4000-8000-000000000001'),true);
  assert.equal(validateGoogleOAuthState(state,'other-profile'),false);
  const conflict=buildConflictDecision({start:'2026-12-29T10:00:00+02:00',end:'2026-12-29T11:00:00+02:00'},[{start:'2026-12-29T10:30:00+02:00',end:'2026-12-29T10:45:00+02:00'}]);
  assert.equal(conflict.blocked,true);
});
