# Full-System Pre-Pilot Acceptance Report

## Baseline and Scope

- Reported private baseline: `f696ddab0148d32d15894ca9997332fa96e73d72`
- Repository HEAD at baseline verification: `f696ddab0148d32d15894ca9997332fa96e73d72`
- Focused implementation commit: `34b36dd73cdb16d74e72205c06df5c690afe010c`
- This report covers local-only implementation and acceptance. No hosted Supabase, Staging, production database, Vercel production project, or pilot writes were modified or enabled.

## Implemented Fixes and Root Causes

- Removed provisioning/routing from the Supabase `SIGNED_IN` auth listener. Normal login and hash verification are now explicit, preventing listener races from routing owners before completion state is known.
- Captured the pending onboarding draft from the login API response before `setSession`, so auth listener metadata updates cannot erase the one-time completion result.
- Existing completed owners now return directly to `/panel`; newly provisioned owners receive the completion screen once and then enter the panel manually.
- Verified provisioning metadata is cleared only after the RPC and verification succeed.
- In-flight provisioning is deduplicated per access token.
- The legacy draft-less onboarding fallback was removed.
- The wizard RPC now distinguishes first completion from repeated completion and skips profile, service, policy, and appearance rewrites for already-completed owners.
- Booking policies and appearance settings use `DO NOTHING` on repeat completion.
- The migration timestamp was corrected from `20261235100000` to `20261234100000`, preserving ordering after `20261234000000_branding_social_storage.sql`.
- A React render-purity lint defect in the owner offer-expiration timestamp was moved to a plain helper.
- Historical local Auth metadata containing password/email/access/refresh fields was sanitized field-by-field. No credential values were printed.
- Reliability acceptance scripts with explicit synthetic passwords were changed to require local environment variables.

## Security Evidence

- Local Auth user count: 22.
- Users containing `booking_signup` metadata: 12 before remediation.
- Historical local sensitive draft field counts before remediation:
  - `password`: 2
  - `email`: 2
  - `accessToken`: 0
  - `refreshToken`: 0
- Local remediation removed the sensitive field names and verified final counts are zero for password, email, accessToken, and refreshToken.
- No hosted Auth/metadata queries or hosted remediation were performed.
- Potential historical hosted exposure is unknown from local evidence. It requires a hosted, read-only security review and owner-approved credential reset/remediation. This report makes no hosted exposure claim.

## Migration and RPC Evidence

- Corrected migration: `supabase/migrations/20261234100000_transactional_wizard_onboarding.sql`.
- Invalid migration filename `20261235100000_transactional_wizard_onboarding.sql` was removed.
- Baseline migration `20261234000000_branding_social_storage.sql` was confirmed in private baseline commit and remains the preceding migration.
- RPC exists in the disposable local app stack: verified by `to_regprocedure(...)=true`.
- Clean replay: BLOCKED. A manually recreated core table database reached migration preflight/dependency setup, but the repository has no standalone complete Supabase baseline seed in this replay harness. The attempted replay stopped on missing baseline guard/functions and was not classified PASS.

## Test Commands and Totals

- `npx tsc --noEmit --incremental false`: PASS.
- `npm run lint -- --quiet`: PASS after owner panel purity fix.
- `npm run build`: PASS, 43 routes generated/processed successfully.
- `node --test lib/*.test.mjs`: PASS, 137 tests.
- `npm run test:business-modules`: PASS, 2 tests.
- Focused onboarding tests: PASS, 6 tests.
- `node accept-final-onboarding-browser.mjs`: PASS for fresh BARBER and BEAUTY journeys.
- `npm run test:e2e -- --reporter=line`: FAIL in environment: 12 passed, 34 failed. Failures were dominated by Playwright navigation to the config-owned `3191` server being blocked and the suite not using the proven `3188` local app stack. It is not a product PASS.
- `npm run test:trainer-api-e2e -- --reporter=line`: BLOCKED. The API suite requires the isolated Docker harness environment variables and loopback-only test CA.

## Browser Acceptance Matrix

| Requirement | Result | Evidence |
|---|---:|---|
| Fresh BARBER signup and three-step onboarding | PASS | `test-results/final-barber-mobile-step3.png` |
| Fresh BEAUTY signup and three-step onboarding | PASS | `test-results/final-beauty-mobile-step3.png` |
| Draft interruption and restoration | PASS | Final script restored: BARBER true, BEAUTY true |
| Verified BARBER business provisioning | PASS | Fresh slug `barber-final-b21voauy1f` |
| Verified BEAUTY business provisioning | PASS | Fresh slug `beauty-final-b21w9ayjgi` |
| One-time completion screen for BARBER | PASS | `completionScreen=true` |
| One-time completion screen for BEAUTY | PASS | `completionScreen=true` |
| First owner dashboard entry | PASS | Desktop and mobile panel screenshots |
| Logout | PASS | Script reached login form after owner session |
| Subsequent direct owner login | PASS | BARBER and BEAUTY directMobileLogin=true |
| BARBER public customer booking | PASS | Booking confirmed |
| BEAUTY public customer booking | PASS | Booking confirmed |
| Customer management link | PASS | Management link captured for both |
| Customer self-cancellation | PASS | BARBER and BEAUTY cancellation true |
| Released slot availability | PASS | Cancellation UI completed and slot released by policy logic |
| Owner calendar visibility | PASS | Final desktop/mobile panel screenshots |
| Owner service/availability editing | PARTIAL | Existing settings persistence unit/E2E evidence remains; not rerun in final browser script |
| Owner cancellation | PARTIAL | Prior acceptance evidence exists; final browser script focused on customer cancellation |
| Duplicate/concurrent booking prevention | PARTIAL | Unit/domain tests passed; final browser script did not prove concurrent browser submission |
| Cross-tenant access denial | PARTIAL | Existing RLS/unit evidence exists; final browser script did not prove a cross-tenant browser access case |

## Screenshots

- [BARBER desktop panel](test-results/final-barber-desktop-panel.png)
- [BARBER mobile direct login](test-results/final-barber-mobile-direct-login.png)
- [BARBER mobile step 3](test-results/final-barber-mobile-step3.png)
- [BARBER mobile public cancellation](test-results/final-barber-mobile-public-cancel.png)
- [BEAUTY desktop panel](test-results/final-beauty-desktop-panel.png)
- [BEAUTY mobile direct login](test-results/final-beauty-mobile-direct-login.png)
- [BEAUTY mobile step 3](test-results/final-beauty-mobile-step3.png)
- [BEAUTY mobile public cancellation](test-results/final-beauty-mobile-public-cancel.png)

## Full-System Regression Status

- Unit regression: PASS, 137/137.
- Business modules: PASS, 2/2.
- Production build: PASS.
- TypeScript: PASS.
- ESLint: PASS.
- BARBER: PASS for onboarding and public booking/cancellation in final browser acceptance.
- BEAUTY: PASS for onboarding and public booking/cancellation in final browser acceptance.
- FITNESS Studio: Existing unit/business coverage passed; genuine isolated Studio browser acceptance was not completed in this turn.
- Public booking: PASS in browser.
- Owner dashboard: PASS in browser at desktop/mobile, with remaining edit/cancellation coverage partial.
- Admin: Existing unit/browser suite evidence did not receive a clean rerun due environment blockers.
- Demo: Existing suite execution was blocked/mixed in the 3191 E2E environment; unit demo isolation passed.
- Hebrew RTL/mobile/error/loading states: Existing implementation and screenshots received partial coverage; full suite rerun remains incomplete.

## Remaining Staging Requirements

- Staging database password/authentication remains a separate gated acceptance item.
- Staging migration baseline and applied migration history remain unresolved by this local-only turn.
- Clean replay evidence must be produced with a complete Supabase baseline/role/extension guard harness.
- Staging RLS, role grants, booking RPC, Auth, public booking, cancellation, and browser acceptance require a dedicated staging-auth approved run.
- Pilot writes remain disabled.

## Repository Status

- Baseline commit: `f696ddab0148d32d15894ca9997332fa96e73d72`.
- Focused implementation files are in the worktree and remain to be committed separately from unrelated dirty/generated changes.
- Hosted Supabase and Vercel production data were not modified.
- Local pilot maintenance mode remains disabled/inactive rather than enabled.

## Explicit Readiness Decision

**NOT READY FOR PILOT.**

Reasons:

1. Fresh BARBER/BEAUTY onboarding and public self-cancellation passed, but service editing, owner cancellation, duplicate/concurrent booking, cross-tenant browser denial, FITNESS browser acceptance, admin, and full clean migration replay are not all proven in this turn.
2. The main existing E2E suite has 34 environment failures and did not produce a clean 46-test pass.
3. Trainer API E2E is externally gated by the isolated Docker harness and test CA.
4. Staging/auth/pilot write gates remain unresolved.

Pilot writes must remain disabled until the clean replay, remaining browser matrices, and Staging acceptance are independently PASS.