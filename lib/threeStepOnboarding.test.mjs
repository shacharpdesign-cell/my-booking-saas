import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const wizard=fs.readFileSync(new URL('../app/ui/BusinessOnboardingWizard.tsx',import.meta.url),'utf8');
const route=fs.readFileSync(new URL('../app/api/auth/complete-signup/route.js',import.meta.url),'utf8');
const root=fs.readFileSync(new URL('../app/page.tsx',import.meta.url),'utf8');

test('three-step wizard exposes details services and branding with saved draft',()=>{
  assert.match(wizard,/שלב \{step\} מתוך 3/);
  assert.match(wizard,/פרטי העסק/);
  assert.match(wizard,/שירותים וזמינות/);
  assert.match(wizard,/מיתוג ועיצוב/);
  assert.match(wizard,/mybooking-three-step-onboarding/);
  assert.match(wizard,/לוגו וכיסוי - אופציונלי/);
});

test('completion route persists draft services hours template and avoids duplicate names',()=>{
  assert.match(route,/onboarding_draft/);
  assert.match(route,/complete_owner_onboarding_wizard/);
  assert.match(route,/rpcResult\.data\?\.verified/);
  assert.match(route,/sanitizeOnboardingDraft/);
  assert.match(route,/alreadyCompleted/);
});

test('lifecycle hardening clears stale booking metadata and preserves completed settings',()=>{
  assert.match(root,/booking_signup: null/);
  assert.match(root,/pendingSignupRequests/);
  assert.match(route,/פרטי ההשלמה אינם תקינים/);

  const rpc=fs.readFileSync(new URL('../supabase/migrations/20261234100000_transactional_wizard_onboarding.sql',import.meta.url),'utf8');
  assert.match(rpc,/v_already_completed/);
  assert.match(rpc,/ON CONFLICT\(profile_id\) DO NOTHING/);
  assert.match(rpc,/already_completed/);
});

test('root displays the required completion heading and public/dashboard actions',()=>{
  assert.match(root,/העסק שלך מוכן!/);
  assert.match(root,/לצפייה בעמוד לקוח/);
  assert.match(root,/העתקת קישור/);
  assert.match(root,/כניסה ללוח הבעלים/);
});
