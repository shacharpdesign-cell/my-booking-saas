# Reliable BARBER/BEAUTY Onboarding Acceptance

## Status

PASS for normal-browser provisioning, verified completion, draft security, idempotency and public booking/cancellation. Storage remains an independent provider blocker.

## Root Cause And Fix

The original browser flow showed completion after account signup because profile provisioning was not awaited or verified. It also stored the password inside the onboarding draft and Auth metadata.

Fixed by:

- Completing provisioning through `complete_owner_onboarding_wizard` in `complete-signup`.
- Returning success only with `completed=true` and `verified=true` after profile, active services, working hours, booking policy and template verification.
- Keeping wizard passwords in component state and passing them only to the auth/signup request, never to drafts or metadata.
- Restricting localStorage and Auth/database drafts to sanitized fields.
- Adding stable `onboarding_key` values for services.
- Adding `profiles_slug_unique_idx` and per-profile service-key uniqueness.
- Reusing existing profiles/services and upserting stable keys for retries.
- Preventing the auth listener from routing pending wizard signup directly to `/panel`.

## Sanitized Network Evidence

BARBER normal login:

- `/api/auth/login`: 200
- `/api/auth/complete-signup`: 200 verified
- `/api/auth/complete-signup` retry: 200 verified

BEAUTY normal login:

- `/api/auth/login`: 200
- `/api/auth/complete-signup`: 200 verified
- `/api/auth/complete-signup` retry: 200 verified

No access, refresh or signup passwords were recorded in acceptance output.

## Before/After Database Assertions

BARBER:

- One profile: `barber-reliable-r20n5el`
- Two active stable-key services:
  - `barber-cut`: `תספורת ועיצוב`, 45 minutes, 180 ILS
  - `barber-style`: `פן ועיצוב שיער`, 45 minutes, 220 ILS
- Template: `noir`
- Working days: Sunday-Friday, 09:00-18:00
- Public appointment before: 0
- Public appointment after: 1
- Cancellation status: cancelled
- Public 09:00 slot returned after cancellation

BEAUTY:

- One profile: `beauty-reliable-b20sb5z`
- Two active stable-key services:
  - `beauty-facial`: `ניקוי עמוק לפנים`, 60 minutes, 360 ILS
  - `beauty-consult`: `ייעוץ עור אישי`, 30 minutes, 180 ILS
- Template: `soft`
- Working days: Sunday-Friday, 09:00-18:00
- Public appointment before: 0
- Public appointment after: 1
- Cancellation status: cancelled
- Public 09:00 slot returned after cancellation

For both accounts:

- Draft `password` key: false
- Draft `email` key: false
- One profile row
- Exactly two active expected services
- Repeated login completion remained verified and did not duplicate profiles/services

## Browser Acceptance

BARBER:

- Normal signup required login before verified completion.
- Interruption draft restored business and service values.
- Verified completion shown only after 200 verified provisioning.
- Public booking confirmed.
- Owner calendar showed the booking.
- UI cancellation restored 09:00 availability.
- UI logout succeeded.

BEAUTY:

- Normal signup required login before verified completion.
- Interruption draft restored business and service values.
- Verified completion shown only after 200 verified provisioning.
- Public booking confirmed.
- Owner calendar showed the booking.
- UI cancellation restored 09:00 availability.
- UI logout succeeded.

## Focused Tests

- TypeScript: PASS
- Focused ESLint: PASS
- Behavioral tests: 15/15 PASS
- Draft credential allowlist: PASS
- BARBER/BEAUTY ranking regressions: PASS
- Auth environment regression: PASS
- Booking result regression: PASS

## Commands

```powershell
npx tsc --noEmit --incremental false
npx eslint app/page.tsx app/ui/BusinessOnboardingWizard.tsx app/api/auth/signup/route.js app/api/auth/complete-signup/route.js lib/onboardingDraft.mjs lib/onboardingDraft.test.mjs lib/threeStepOnboarding.test.mjs
node --test lib/onboardingDraft.test.mjs lib/threeStepOnboarding.test.mjs lib/bookingResult.test.mjs lib/barberSmartFill.test.mjs lib/beautySmartFill.test.mjs lib/authEnvironmentRegression.test.mjs
node accept-reliable-wizard-barber.mjs
node accept-reliable-wizard-barber-login.mjs
node accept-reliable-wizard-beauty.mjs
node accept-reliable-wizard-beauty-login.mjs
node accept-reliable-wizard-public-cancel.mjs
node accept-reliable-logout-idempotency.mjs
```

## Remaining Blocker

Supabase Storage browser image lifecycle remains independent and blocked by the clean provider/tenant RLS context. It does not block wizard completion.

No hosted changes or deployment occurred.
