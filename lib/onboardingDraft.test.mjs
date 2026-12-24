import test from 'node:test';
import assert from 'node:assert/strict';
import { sanitizeOnboardingDraft } from './onboardingDraft.mjs';

test('onboarding drafts strip password email and unknown sensitive fields', () => {
  const draft=sanitizeOnboardingDraft({
    businessType:'barber',businessName:'  מספרה אמיתית  ',phone:'050-0000000',address:'רחוב 1',slug:'barber-real',
    email:'owner@example.test',password:'PlainTextSecret',accessToken:'sensitive-token',refreshToken:'sensitive-refresh',
    services:[{key:'barber-cut',name:'תספורת',duration:45,price:180}],workingDays:[0,1,2],startTime:'09:00',endTime:'18:00',templateId:'terra',
  });
  assert.ok(draft);
  const serialized=JSON.stringify(draft);
  assert.doesNotMatch(serialized,/PlainTextSecret|owner@example\.test|accessToken|refreshToken|password|email/);
  assert.equal(draft.businessName,'מספרה אמיתית');
  assert.equal(draft.services[0].key,'barber-cut');
});

test('onboarding draft allowlist rejects unsupported type and invalid services', () => {
  assert.equal(sanitizeOnboardingDraft({businessType:'wellness'}),null);
  assert.equal(sanitizeOnboardingDraft({businessType:'beauty',services:[{key:'x',name:'',duration:30,price:100}]})?.services.length,0);
});
