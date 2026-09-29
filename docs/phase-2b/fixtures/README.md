# Phase 2B Synthetic Fixtures

> **SYNTHETIC TEST DATA ONLY**  
> **DO NOT RUN AGAINST PRODUCTION**

These fixtures are deterministic test inputs and expected outcomes for isolated
Phase 2 booking-engine tests and future Smart Fill ranking tests. They contain no
real customer data and have not been executed.

## Files

- `synthetic-seed.sql` inserts two synthetic businesses, seven services, 24
  business-scoped synthetic customer records, 103
  deterministic historical appointments, and seven isolated booking-engine
  scenario appointments.
- `EXPECTED-RESULTS.md` is the test oracle, including booking, security,
  concurrency, timezone, status, and Smart Fill cases.
- `actors.json` defines PLATFORM_ADMIN, OWNER_A and OWNER_B test identities.
- `businesses.json` tags BUSINESS_A as `barber` and BUSINESS_B as
  `nail_technician`; category persistence is deferred to Phase 2C.
- `phone-normalization-vectors.json` contains test-only Israeli-mobile parser
  inputs and expected E.164 results. Outbound delivery must remain disabled.
- `smart-fill-ranking.json` is a machine-readable ranking oracle, not an
  implementation or outreach authorization.

## Isolation and Preconditions

The seed is only for a disposable local/test Supabase database after a compatible
Phase 2A foundation and Phase 2B schema are installed. It requires the
`duration_minutes_snapshot`, `slot_interval_minutes`, `services.is_active`, and
`appointments.price_snapshot` fields, the Phase 2 status/check constraints, and
the exclusion constraint. It also expects a `customers` table with
`UNIQUE(profile_id, normalized_phone)`, owner-only RLS, and a same-business
appointment-to-customer FK. It must not be run against the current production
schema or the current Phase 2A proposal as-is.

Fixture provisioning is a test-harness operation, not an application booking
path. The isolated harness must provide a dedicated fixture-loading context that
can insert the planned history without weakening the tested application roles.
The Phase 2A appointment write-barrier trigger must not be bypassed by changing
production settings or roles. Prefer provisioning fixture history in a separate
pre-cutover synthetic database snapshot, or use a separately reviewed
test-only loader/setup sequence in a disposable database. Any Phase 2B mutation
guards must be restored before booking/security tests begin.

The Phase 2A proposal is data-bound to exactly two verified historical rows and
one specifically approved profile deletion; it also installs an appointment
write barrier. It is not a general-purpose synthetic bootstrap. Use a separately
reviewed disposable test baseline that substitutes synthetic identities and
contains no production evidence/remediation. Never copy the production-bound
Phase 2A bindings into this fixture.

An isolated test harness must create the three fake Auth users listed in
`actors.json` before the seed runs. The fixture SQL only checks their UUIDs in
`auth.users`; it does not insert Auth users or read email/metadata. PLATFORM_ADMIN
has no admin grant or business membership in Phase 2B; admin authorization is
deferred to Phase 2C. Run the seed with a disposable test loader, never with
application/browser credentials.

The script refuses to proceed unless the session explicitly sets
`app.phase2b_fixture_mode` to `synthetic-only`, the two synthetic Auth IDs exist,
and all fixture IDs are absent. It inserts in one transaction and asserts the
expected row counts. A duplicate run fails rather than overwriting fixture data.
Do not weaken these guards to make the script run against another database.

For local PostgreSQL timezone testing, use its installed `Asia/Jerusalem` rules.
DST case discovery and expected classifications must come from the test
database's timezone rules, not manually entered UTC offsets. Record the
PostgreSQL version and timezone-data version with test results.

Phone vectors are parser/identity test values only. The test harness has no
network and no notification worker. Never use them for SMS, WhatsApp, voice calls,
or any external delivery. They do not assert ownership or consent.

No fixture SQL has been executed. Creating these files does not authorize any
database action.