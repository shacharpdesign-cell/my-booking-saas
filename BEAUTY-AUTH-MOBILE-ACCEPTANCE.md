# BEAUTY Auth and Mobile Acceptance

Date: 2026-12-24

## Status

- BEAUTY owner Auth: BLOCKED by isolated GoTrue identity inconsistency.
- Normal owner login: BLOCKED for BEAUTY; no direct auth-table patch used.
- BARBER normal mobile login: PASS for Home, Calendar and Customers.
- BEAUTY public booking: PASS page accessible.
- Smart Fill real persistence: PASS for database/ranking/offer/acceptance.
- BEAUTY owner/ customer browser refill journey: PARTIAL due owner auth blocker.

## Supported Auth Attempt

- Used the GoTrue `/auth/v1/admin/users` API and `/auth/v1/admin/users/:id` endpoint.
- Admin create/delete/get results showed an existing inconsistent identity state.
- GoTrue logs reported `user_not_found` and duplicate/database transaction errors.
- No direct `auth.users` or `auth.identities` patch was used in this continuation.

## Preserved Data

- BEAUTY customers: 120.
- BEAUTY appointments: 801, including one refill.
- Accepted fallback offer: `5bdd2f60-43fe-453c-b347-12c976634467`.
- Accepted refill appointment: `dd6c9a8c-b964-402a-85c4-f3aaa6ecedf8`.

## Working URLs

- Owner: `http://127.0.0.1:3188/panel`
- BEAUTY public: `http://127.0.0.1:3188/beauty-local-sprint`
- Clean built owner: `http://127.0.0.1:3211/panel`

## Secure Credential File

- `C:\secure-release\isolated-beauty-sprint-owner.txt`

The file is outside the Git workspace and contains the synthetic BEAUTY email/password test fixture. It does not contain hosted credentials.

## Mobile Evidence

- [Public BEAUTY](test-results/beauty-public-auth-independent-mobile.png)
- [Accessible owner Home](test-results/accessible-mobile-real-home.png)
- [Accessible owner Calendar](test-results/accessible-mobile-real-calendar.png)
- [Accessible owner Customers](test-results/accessible-mobile-real-customers.png)

## Verification

- 4/4 focused BEAUTY persistence/ranking/atomic tests passed.
- Final build passed.
- Final lint passed with no errors.
