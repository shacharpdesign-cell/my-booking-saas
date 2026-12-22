# P0 Core Product Stabilization Report

Date: 2026-12-21

## Release decision

Local release candidate: **GO** for disposable/controlled local acceptance.
Hosted Staging: **NO-GO** until migration authority, dedicated synthetic Auth identities and separate activation approval are available.

## Confirmed root causes

1. Fullstack Next.js server used `next dev`, exposing development overlay behavior. The disposable Playwright web server now uses `npm run build && npm run start`.
2. Waitlist capture used `booking_api` but the waitlist grant omitted that role. Added additive grant migration.
3. Owner waitlist RPC omitted `offer_consent`; the owner contract now exposes it explicitly.
4. Waitlist UI used `Promise.all`, allowing readiness assessment failure to hide persisted waitlist rows. The UI now loads waitlist and readiness independently.
5. Public waitlist browser fixture incorrectly used an available Wednesday slot. It now uses a genuinely closed Saturday date for waitlist capture and a Wednesday slot for availability.
6. Platform-admin loopback redirect logic allowed loopback HTTP only in development, preventing production-server disposable validation. It now allows only localhost/127.0.0.1 HTTP; HTTPS remains required for deployed hosts.
7. Signup was inserting profile/services through broad/restricted clients. It now calls an authenticated, tenant-bound onboarding RPC that derives owner identity from Auth and creates inactive drafts with retry deduplication.
8. Full repository lint was scanning generated `.next`, redesign snapshot and test workdir artifacts. ESLint ignores now exclude those generated areas.

## Implementation changes

- Onboarding RPC: `supabase/migrations/20261226040000_owner_onboarding_starter_services.sql`
- Waitlist API grant: `supabase/migrations/20261226020000_waitlist_booking_api_grant.sql`
- Waitlist consent return contract: `supabase/migrations/20261226030000_owner_waitlist_offer_consent.sql`
- Signup route: `app/api/auth/complete-signup/route.js`
- Waitlist owner UI: `app/panel/WaitlistAndReadiness.tsx`
- Waitlist demand API server diagnostics: `app/api/growth/demand/route.js`
- Platform-admin loopback redirect: `app/api/admin/businesses/route.js`
- Disposable production server: `playwright.supabase-fullstack.config.js`
- ESLint generated-artifact ignores: `eslint.config.mjs`

## Actual verification

### Clean fullstack suite

Exit code: `0`.

- 4/4 Playwright tests passed.
- Real local Auth, PostgREST/RLS, owner settings, admin authorization, barber booking/cancellation, trainer capacity/cancellation and TLS-verified booking API passed.
- Waitlist capture, consent-bearing owner RPC, offer flow and slot/tenant behavior passed in the fullstack integration run.

### Repository verification

- Full repository ESLint: exit 0, no findings after generated-directory ignore and stale test variable cleanup.
- TypeScript: exit 0.
- Production build: exit 0, 31 routes.
- Focused units: 22/22 passed.
- Standalone sales/industry regressions: 11/11 passed.

### Disposable SQL

- The fullstack runner applied and passed notification, waitlist, business, RLS, trainer and concurrency setup.
- Waitlist and onboarding migrations remain un-applied to any Hosted database.

## Remaining blockers

- Hosted migration application requires separate approval and migration-baseline resolution.
- Staging needs dedicated synthetic/genuine Auth identities and profile bindings.
- Pilot writes remain disabled.
- Meta real delivery remains disabled.
- No external message or production deployment was performed.

## Local review URLs

- Real stabilized application: `http://127.0.0.1:3204`
- Standalone owner/notification candidate: `http://127.0.0.1:3199`
- Public sales demo: `https://mybooking-sales-demo.vercel.app/sales`

## Hosted Staging next steps

1. Confirm migration ledger and hash inventory.
2. Apply approved migrations in reviewed order only.
3. Provision dedicated synthetic owner/customer identities.
4. Run Staging Auth/RLS/cancellation/waitlist acceptance.
5. Keep pilot writes false until separate activation approval.
