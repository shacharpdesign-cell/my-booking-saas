# Phase 2B: Authoritative Booking and Business-Scoped Customers

Status: this directory is a local design/test artifact, not a deployment source.
Production has separately verified Phase 2A/2B booking roles, RPCs, and booking
constraints. The checked-in Phase 2B proposal is not the SQL record of that
deployed state; its preflight deliberately rejects existing Phase 2B objects.
Do not run SQL from this directory against Production.

## Actor and Business Model

There are three distinct actors: Business Owner, Customer, and Platform Admin.
Only owners and platform operators authenticate in the MVP. Public customers do
not need Auth accounts. A customer phone match is an **unverified
business-contact key**, not proof of a unique person and not marketing consent.

For Phase 2A/2B, keep `profiles` as the transitional business entity and preserve
`auth.users.id = profiles.id`. Do not rename the table or add
`business_memberships` in this phase. This is a deliberate one-owner-per-business
transition, not the final domain model. A future additive migration may introduce
`businesses` and `business_memberships`, initially mapping each existing profile
ID to a business ID so service and appointment references need not be rewritten
first.

Phase 1 adds `profiles.business_type` with the controlled values `barber` and
`trainer`; existing rows default to `barber`. This is a module discriminator,
not an industry taxonomy or authorization claim. The current appointment engine
remains compatible for barbers. Applied after Phase 2B, the Phase 1 migration
adds a database trigger that rejects trainer appointment inserts and reschedules
through the already-installed booking RPCs. Trainer routes remain unavailable
until trainer-specific booking operations exist.

Industry category and platform-activity analytics remain Phase 2C concerns;
they are not prerequisites for safe booking and must not expand Phase 2A/2B.
Platform-admin authorization/business operations are the separate MVP described
below. Synthetic fixture category metadata is independent of
`profiles.business_type`.

## Super Admin MVP

The local Super Admin MVP adds a private `phase2_private.platform_admins`
registry, audited business creation/status RPCs, and an `active`/`suspended`
business status. There is no client-editable admin flag and no API for an admin
to grant admin authority. The initial platform-admin grant must be inserted by a
trusted database operator after `20261029160000_platform_admin_mvp.sql`; normal
app users cannot write the registry. Use the existing Auth user ID for that grant.

The Admin Route Handler validates the caller with Supabase Auth and then checks
`platform_admin_check()` using that caller's JWT. The browser never receives an
Auth Admin credential. The server-only `SUPABASE_SERVICE_ROLE_KEY` is required
for owner invitations and used only by the Route Handler to call the Auth Admin
invite API; business creation and
activation run through admin-authorized database RPCs. Existing Auth invitation
links use the Supabase project's configured Site URL/redirect allowlist.
Configure the server-only `APP_BASE_URL` to the canonical app origin and add
`/invite` to the Supabase Auth redirect allowlist before sending invitations.

New businesses are created suspended. Activation is an explicit admin RPC;
public catalogs/availability omit suspended businesses and an appointment
trigger rejects booking/rescheduling while suspended. Existing businesses
are backfilled active while future profile inserts default to suspended; their
profile IDs, owner IDs, and appointments are not rewritten. If an invitation
succeeds but business creation fails, the route returns a partial-completion
response with a recovery ID. If that response is lost, an operator can obtain
the invited Auth User ID from the trusted Auth console and enter it in the
recovery field; the server verifies that account email matches before retrying.
Identical retries return the same profile, while conflicting details for an
existing owner are rejected.
For self-service signup, pending business details are stored in Auth user
metadata. When email confirmation prevents an immediate session, the profile is
created only after an authenticated sign-in as that owner; existing profiles
are not overwritten. If profile creation fails, the owner can retry sign-in or
contact support. The business remains subject to the same activation gate.
Admin business writes also respect the Phase 2B pilot write gate. Creation and
activation remain unavailable while `writes_enabled=false`; open that gate only
through the reviewed pilot procedure after the trusted app and smoke checks are
ready.

The first platform-admin grant is intentionally not seeded by the migration.
After reviewed deployment, a trusted database operator must add the initial
admin's existing Auth UUID to `phase2_private.platform_admins`; do not add a
bootstrap web endpoint or self-service promotion flow.

## Trainer Session MVP

The local additive migration `20261030110000_trainer_sessions_mvp.sql` keeps
trainer classes out of barber `appointments`. `trainer_series` defines bounded
weekly recurrence, `trainer_sessions` materializes occurrences, and
`trainer_registrations` stores one participant per seat. Composite foreign keys
keep services, sessions, customers, and registrations within the same profile.

Only `booking_executor` RPCs can write trainer tables. Public RPCs return safe
future session summaries and accept/cancel registrations through the
server-only `booking_api`; owner RPCs derive the profile from `auth.uid()`. A
session-row lock serializes registration, cancellation, and capacity changes.
Reserved and attended registrations consume capacity; reducing capacity below
that count is rejected. A GiST exclusion constraint blocks overlapping
scheduled sessions for the same trainer. Weekly expansion is idempotent and
resolves local times through the existing Asia/Jerusalem resolver.

`trainer_owner_list_series()` returns the authenticated owner's recurring-series
metadata and materialized occurrence counts only. It derives tenant identity
from `auth.uid()` and is executable only by `authenticated`; no series ID or
profile filter is trusted from the client.

Cancelling a registration revokes its one-use hashed token. Owners may cancel a
session or stop a recurrence; stopping a series cancels only future scheduled
occurrences and reserved registrations. Completed sessions preserve attendance
history. The trainer migration and SQL/concurrency tests are local artifacts;
do not apply them to Production without separate review and authorization.

## Phase 2B Booking Authority

One database booking engine is used by public creation, owner rescheduling, and
future trusted callers. Safe catalog and availability operations return only
allowlisted business/service fields and bookable start instants/local labels.
They never return appointment rows, occupied intervals, customer history, names,
phones, or customer IDs.

Public creation accepts slug, service ID, requested instant, name, and phone.
The backend/database resolves the business and active same-business service,
derives duration, end time, scheduled status, and snapshots, and rechecks the
slot transactionally. Direct appointment DML stays revoked. Phase 2A's
`appointments_no_overlap` `[start,end)` exclusion remains the final race guard;
conflict SQLSTATE 23P01 becomes the safe `unavailable` result.

Proposed operation boundary:

- The additive Phase 1 migration installs `public.public_business_type(text)`,
  which returns only the controlled module type. It does not change the existing
  `public_booking_catalog(text)` signature. `public.public_available_slots(text,uuid,date)`
  remains advisory; the appointment trigger is the final type guard for the
  already-installed mutation RPCs.
- `public.booking_create(text,uuid,date,time without time zone,text,text,text)`
  accepts slug, service, Jerusalem-local date/time label, booking name, and
  canonical phone plus a server-generated cancellation-token hash. Passing civil
  date/time preserves gap/fold information for PostgreSQL to validate before
  resolving an instant. It returns a stable text result code, never an
  appointment/customer ID. Only `booking_api` may execute it.
- `public.owner_create_appointment(uuid,date,time without time zone,text,text,text)`
  accepts service, Jerusalem-local date/time label, booking name, and canonical
  phone plus a cancellation-token hash for the authenticated owner. It derives
  the business from `auth.uid()` and uses the same private validation,
  customer-resolution, and insertion path; it accepts neither a profile ID nor
  a customer ID.
- `public.owner_transition_appointment(uuid,text)` and
  `public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)`
  are authenticated owner operations; identity comes from `auth.uid()`.
- `public.customer_appointment_management(text)` and
  `public.customer_cancel_appointment(text,text)` are executable only by the
  server-side `booking_api` role. Management links use a random 256-bit bearer
  token in the URL fragment; only its SHA-256 hash is stored. Tokens expire 30
  days after appointment end and are deleted when the appointment is cancelled,
  completed, marked no-show, or otherwise terminally transitioned. Rescheduling
  extends expiry to 30 days after the new end time. The Route Handler accepts the
  raw token in a POST body and returns no appointment ID or customer phone.
- `phase2_private.create_appointment(...)` is the shared insertion primitive for
  normal booking and future trusted Smart Fill claims. Private validation and
  customer-resolution helpers are not PostgREST-exposed and have no app-role
  EXECUTE grants.

Public creation passes through a Next.js Route Handler. It parses the raw phone
with the pinned libphonenumber implementation, then calls `booking_create` using
a server-only, least-privileged database role (`booking_api`) granted execute on
exactly `booking_create`, `consume_booking_rate_limit`,
`customer_appointment_management`, and `customer_cancel_appointment`, with no
table access or `BYPASSRLS`. The migration proposal defines a
dedicated LOGIN role `booking_api` used only by a server-side PostgreSQL client
from the trusted Next.js route; it has no table privileges and no grants to
`anon`/`authenticated`. Its password is provisioned out-of-band and must never
appear in the migration or browser bundle. Do not sign this role with the
project-wide Supabase JWT secret. `booking_executor` is a distinct
NOLOGIN/NOBYPASSRLS function owner; it has narrow base-table grants and
role-specific RLS policies. It is not inheritable by app roles. Custom LOGIN
role connectivity, TLS/pooler support and credential provisioning must be proven
in local Supabase/staging before cutover. If the hosted project cannot provide
this trust boundary, stop and redesign; do not fall back to anonymous execution
or browser service-role credentials. Configure the server-only
`BOOKING_DATABASE_URL` with the restricted `booking_api` connection. Never use
that variable with a Supabase service-role key. Owner operations use the
authenticated JWT and check `auth.uid()` in the database. Because Supabase
controls the `auth` schema ACL, `booking_executor` does not receive schema
access; a postgres-owned `phase2_private.current_auth_uid()` wrapper exposes
only the authenticated subject to that role.

The database validates the canonical Israeli-mobile E.164 envelope as defense in
depth; the trusted server parser enforces actual mobile type/validity using the
pinned libphonenumber metadata. It never
returns customer existence, ID, stored name, or history. Rate limiting and
notification delivery are separate server concerns; no outbound contact is part
of this phase.

Customer cancellation is allowed while `appointments.start_time` is at least
`profiles.cancellation_notice_hours` ahead of database time. New profiles default
to 24 hours; owners may configure 0 through 720 hours. Equality at the cutoff is
allowed. Cancellation updates the existing appointment to `cancelled` and records
`cancelled_at`, `cancelled_by='customer'`, and an optional reason up to 500
characters; it does not delete history. Tokens are single-use because a cancelled
appointment revokes/deletes its token hash. Booking-management messages are not
sent automatically; the customer receives a copyable link after booking.

The atomic `INSERT ... ON CONFLICT DO NOTHING` customer resolution is retained;
it does not return a different code or payload when the contact already exists.
However, the insert-vs-conflict path may have measurably different latency; this
is a residual customer-existence timing side-channel. Do not claim constant-time
behavior or use this API as a customer lookup. The public booking route applies a
database-backed limit of five attempts per minute per business/source-IP bucket.
The source IP is HMACed with `BOOKING_RATE_LIMIT_SECRET`; no raw IP or phone is
stored in the rate table. The application accepts a single `X-Forwarded-For`
IP only when `VERCEL=1`; it does not use `X-Real-IP`. Verify that the actual
Vercel ingress overwrites client-supplied forwarding headers and that no
alternate ingress can reach the application while asserting that runtime flag.
The local proxy is a maintenance gate and does not sanitize those headers.
This rate limit is not a
replacement for abuse monitoring or a provider-level edge/WAF limit. For the same
booking outcome, new and existing contacts must receive identical public status,
body, and error mapping. Keep atomic customer resolution unchanged.

Database mutation result codes are stable values: `BOOKED`, `BUSINESS_NOT_FOUND`,
`SERVICE_NOT_FOUND`, `SERVICE_INACTIVE`, `INVALID_LOCAL_DATE`, `INVALID_START`,
`OUTSIDE_HOURS`, `OFF_GRID`, `PAST_APPOINTMENT`, `SLOT_CONFLICT`, `INVALID_PHONE`,
`INVALID_CUSTOMER`, `UNAUTHORIZED`, `INVALID_STATUS_TRANSITION`,
`RESCHEDULED`, `UPDATED`, and `INTERNAL_ERROR`. When the Phase 1 appointment
type guard rejects an existing RPC write, its current exception mapping returns
the generic `INTERNAL_ERROR`; it never inserts an appointment for a trainer.
The local proposal maps PostgreSQL deadlocks during owner rescheduling to
`SLOT_CONFLICT`, matching booking's existing deadlock handling; other unexpected
errors remain `INTERNAL_ERROR`. This proposal is not a production deployment.
The Next.js route maps
`SLOT_CONFLICT` to the customer-safe “This appointment is no longer available.”
The public booking API returns 201 for `BOOKED`, 409 for `SLOT_CONFLICT`,
400 for known customer/slot validation results, and 503 for `PILOT_CLOSED`,
`INTERNAL_ERROR`, or an unexpected result. It must never pass raw database
exception text to a client.

Although availability may return a start instant as a convenience, clients submit
the corresponding Jerusalem-local date/time label back to create/reschedule. The
database resolves and validates the label again. This preserves nonexistent and
ambiguous DST input for rejection instead of trusting browser normalization.

Public availability is advisory. Slot generation is opening-anchored using
Jerusalem wall-clock labels and the business's `slot_interval_minutes`; the full
real-elapsed service duration must fit. Resolve openings, closings and candidate
labels through PostgreSQL's `Asia/Jerusalem` timezone rules and accept a label
only if it maps to exactly one instant. Ambiguous/nonexistent labels and boundary
times fail closed. No UTC+2/+3 assumptions, overnight schedule, or historical
appointment rewrite is permitted.

## Customer Contact Identity

Phase 2B adds a `customers` table with at least:

| Field | Contract |
| --- | --- |
| `id` | UUID primary key; stable business-contact record ID. |
| `profile_id` | Business scope; restrictive FK to the transitional `profiles` entity. |
| `name` | Canonical/display name; not overwritten from an anonymous repeat booking. |
| `normalized_phone` | Canonical Israeli mobile in E.164 (`+972...`). |
| `created_at`, `updated_at` | Server-managed timestamps. |

Enforce the named constraint
`customers_profile_id_normalized_phone_key UNIQUE(profile_id, normalized_phone)`,
never global phone uniqueness.
The same canonical phone in two businesses creates two independent customer IDs.
Within one business, repeated valid booking input resolves to the same contact
record. This means “same contact key in this business,” not verified physical
identity.

Appointments gain nullable `customer_id` for existing history and require a
valid business-scoped customer reference for new appointments after cutover.
Use a composite reference `(profile_id, customer_id)` to a matching unique key on
customers, preventing cross-business appointment/customer links. Use restrictive
delete behavior in this phase; no irreversible customer deletion/erasure path is
implemented.
Keep `customer_name` and `customer_phone` booking-time snapshots unchanged when
the customer record changes. Historical appointments remain unlinked until a
separately reviewed, collision-aware backfill. Customer deletion/erasure behavior
is deferred to a dedicated privacy policy; Phase 2B must not implement
irreversible deletion. Choose FK behavior that preserves appointments and their
snapshots and does not cascade-delete history.

### Phone Contract

MVP accepts valid Israeli mobile numbers only; reject fixed-line and foreign
numbers. Accept standard Israeli national input with ordinary visual separators
and valid explicit Israeli international form. Canonical storage is E.164
`+972...`, with the national trunk prefix handled by the parser. Reject invalid,
ambiguous, extension-bearing, or unsupported forms; never guess or repair digits.

Use a maintained, exact-version-pinned libphonenumber-based implementation
(proposed: `libphonenumber-js` with pinned metadata) at a trusted server boundary.
Do not implement normalization with string replacement. Because anonymous users
must not call a customer-resolving database function directly, the API/RPC
boundary must prevent bypass of that canonicalizer; the final least-privilege
server-to-database credential/role design is a Phase 2B implementation gate.
Database uniqueness remains authoritative for concurrent resolve/create.

Resolve/create the customer and create the appointment in the same transaction.
On a match, return no indication that a record existed, do not return its ID or
profile, and do not overwrite its established name. Store the booking-time name
and canonical phone as appointment snapshots. Avoid contact data in logs/errors.
Keep all outbound notifications disabled in synthetic tests.

### Historical Linking

Backfill is a separate, non-destructive operation after normalization has been
reviewed. Group only within a business. A single unambiguous canonical key may
link to one business-scoped customer; collisions, invalid numbers, and uncertain
formatting remain unlinked for review. Never merge across businesses or silently
rewrite appointment snapshots. Do not treat normalization as phone verification.

## RLS and Public Privacy

RLS on customers is enabled. Authenticated owners may SELECT only customer rows
whose `profile_id = auth.uid()` under the transitional identity model. There is
no owner direct UPDATE/DELETE grant in this foundation; customer insertion and
resolution are through the trusted booking boundary, not a browser upsert.
Anonymous roles receive no table privileges or customer lookup RPC. Public
booking accepts a phone but receives only a generic booking outcome,
not the pre-existing contact's name, ID, history, or existence. Owner appointment
access remains business scoped. The Phase 2A write barrier is replaced only in
the same controlled cutover that installs and verifies authoritative mutation
operations; do not separately disable it.

## Phase 2C: Business Taxonomy and Analytics

Keep these out of Phase 2B unless an implementation dependency is demonstrated.

- Add a controlled primary business category, initially `barber` and
  `nail_technician`, with extensible taxonomy values for later appointment-based
  categories. Never infer it from the display name or service list.
- The Super Admin MVP above establishes the separate platform-admin grant.
  Future Phase 2C analytics must continue to keep admin separate from ownership
  and expose narrowly scoped aggregates, never `SELECT *` over tenant PII.
- Add business activity events written by authoritative operations for metric
  reliability. Qualifying event types: appointment creation, owner cancellation,
  owner status transition, owner reschedule. Do not count page views, logins, or
  dashboard visits. Events contain business ID, event type and server timestamp;
  do not copy customer name/phone into analytics events.
- Registered business: legitimate, non-deleted, non-test/demo business.
- Active business: a registered business with at least one qualifying authoritative
  operation during the trailing 30 days.
- New business: registered during the trailing 30 days; this overlaps active or
  inactive.
- Inactive business: registered, non-deleted and without a qualifying operation
  during the trailing 30 days. Track suspended/deleted/test/demo separately.
- Customer metrics count contacts per business and the sum of business-scoped
  customer records. Do not claim unique platform people.

Platform admin defaults to aggregate metrics: business counts/category
distribution, appointment counts and trends, customer-record aggregates and
usage/adoption. Customer names, phones and appointment-level details are not
visible by default. Subscription, plan and trial metrics are later scope.

## Smart Fill Compatibility

Smart Fill is not implemented here. Future candidate history uses the
business-scoped `customer_id`, not raw-phone grouping. A future offer wrapper
must call the exact same private create-booking primitive after its own
offer/token checks; it must not add a second availability or overlap engine.
Contact-key matches are not marketing consent. Outreach, consent, verification,
retention and erasure require later privacy design.

## Pilot Deployment Controls

Use the practical first-pilot package in [`docs/pilot/README.md`](../pilot/README.md). It covers three unassigned business slots, owner onboarding, configuration validation, status transitions, acceptance, activation, and rollback. It does not enable pilot writes.

Required runtime variables:

- `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` for the browser
  client. Never use a service-role key in either variable.
- `BOOKING_DATABASE_URL` as a server-only secret for the `booking_api` PostgreSQL
  login. `lib/bookingDatabase.js` verifies the connected `current_user` is
  `booking_api` and TLS is active before each pooled connection is used. The
  migration creates the role without a password; provision one out-of-band and
  verify the deployed host/pooler permits this custom login over TLS.
- `SUPABASE_SERVICE_ROLE_KEY` is required only by the Super Admin invitation
  Route Handler. Keep it server-only and use it only for `auth.admin.inviteUserByEmail`;
  never use it for business RPCs or expose it to browser code.
- `BOOKING_RATE_LIMIT_SECRET`, a cryptographically random secret of at least 32
  bytes, used only server-side to HMAC the trusted source-IP/business rate bucket.
- `APP_BASE_URL` as a server-only canonical origin for owner invitation redirects;
  allow its `/invite` URL in Supabase Auth redirect settings.
- `PILOT_MAINTENANCE_MODE=true` during the maintenance window. The Next `proxy.js`
  returns no-store 503 responses for app/API traffic.

The pilot booking limit is five attempts per minute per business/source-IP pair.
On Vercel, the API accepts only a valid single IP address from `X-Forwarded-For`
when the Vercel system environment variable `VERCEL=1` is present. Vercel
documents that it overwrites this header and does not forward external values,
preventing IP spoofing. Outside Vercel, the application fails closed rather than
trusting client-supplied forwarding headers. Enable Vercel system environment
variables for the deployment. The source/business pair is HMACed with
`BOOKING_RATE_LIMIT_SECRET` before it reaches PostgreSQL; the database retains
only the bucket hash and counter/window, not source IPs or phone numbers.

The database `phase2_private.pilot_control` row starts with `writes_enabled=false`.
The migration installs write-guard triggers on profiles, services, appointments,
and customers, and the mutation/rate-limit functions also fail closed. Do not
enable writes until code, the `booking_api` connection, and smoke checks are ready.
With the deployment/maintenance fence still active, a trusted database operator
opens the pilot explicitly:

```sql
UPDATE phase2_private.pilot_control
SET writes_enabled = true, updated_at = clock_timestamp()
WHERE singleton = true;
```

To close it again, set `writes_enabled = false` and enable
`PILOT_MAINTENANCE_MODE`. Because authenticated RPCs can be called directly from
already-open Supabase clients, the maintenance window must also restrict the
Supabase/PostgREST API at the project/network edge while writes are disabled;
the Next proxy alone cannot intercept direct Supabase requests. Do not expose
the database flag to browser roles.

Business-type release sequence for the existing Production Phase 2A/2B schema:

1. Do not apply either Phase 2A or Phase 2B proposal to Production. Their schema
  and role objects already exist, and the Phase 2B preflight is intentionally
  non-idempotent.
2. On a restored Supabase staging project, verify the existing Phase 2B roles,
  profile executor SELECT policy, required RPC signatures, validated booking
  constraints, and TLS `booking_api` connectivity. Then rehearse only the
  additive `20261029120000_business_type.sql` migration and its regression test.
3. Before Production release, require independent review of both additive
  migrations, separate execution authorization, a recovery point, and the
  approved maintenance/write gate. Set `PILOT_MAINTENANCE_MODE=true`, confirm
  `writes_enabled=false`, and restrict direct Supabase/PostgREST access at the
  project/network edge.
4. Apply `20261029120000_business_type.sql` after its preflight confirms the
  verified Phase 2B schema. Verify its column grants, scalar RPC, fixed
  function settings, trigger owner, and enabled appointment guard.
5. Apply `20261029160000_platform_admin_mvp.sql` while the write gate remains
  closed. Verify RPC grants/audit and then bootstrap the first admin by adding
  an existing Auth UUID to `phase2_private.platform_admins` through the
  separately approved trusted-operator procedure.
6. Configure `APP_BASE_URL`, the server-only `SUPABASE_SERVICE_ROLE_KEY`, and
  the Supabase Auth `/invite` redirect allowlist.
7. Deploy the matching app code while traffic remains gated. Run the targeted
  barber/trainer smoke checks, then reopen only through the approved pilot gate.
  If any check fails, keep writes disabled and restore maintenance mode. Do not
  widen rate limits or expose a service-role key.

Read-only Phase 2A postflight check. Supply `phase2a_evidence_id_a` and
`phase2a_evidence_id_b` from the reviewed production migration using `psql -v`;
do not copy IDs from another environment:

```sql
SELECT
  EXISTS (SELECT 1 FROM pg_catalog.pg_trigger
       WHERE tgrelid='public.appointments'::regclass
        AND tgname='phase2a_appointment_write_barrier'
        AND NOT tgisinternal) AS write_barrier_active,
  EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid='public.appointments'::regclass
        AND conname='appointments_no_overlap' AND contype='x') AS overlap_guard_present,
  (SELECT count(*) FROM public.appointments
   WHERE id IN (:'phase2a_evidence_id_a'::uuid,
                :'phase2a_evidence_id_b'::uuid)) AS bound_history_rows;
```

Read-only Phase 2B postflight checks:

```sql
SELECT
  to_regclass('public.customers') IS NOT NULL AS customers_present,
  to_regclass('phase2_private.appointment_cancellation_tokens') IS NOT NULL AS token_store_present,
  to_regclass('phase2_private.pilot_control') IS NOT NULL AS pilot_gate_present,
  NOT EXISTS (SELECT 1 FROM pg_catalog.pg_trigger
          WHERE tgrelid='public.appointments'::regclass
           AND tgname='phase2a_appointment_write_barrier'
           AND NOT tgisinternal) AS phase2a_barrier_removed,
  (SELECT writes_enabled FROM phase2_private.pilot_control WHERE singleton) AS writes_enabled;

SELECT
  has_function_privilege('booking_api', 'public.booking_create(text,uuid,date,time without time zone,text,text,text)', 'EXECUTE') AS booking_api_create,
  has_function_privilege('booking_api', 'public.consume_booking_rate_limit(text)', 'EXECUTE') AS booking_api_rate_limit,
  has_function_privilege('booking_api', 'public.customer_cancel_appointment(text,text)', 'EXECUTE') AS booking_api_cancel,
  has_table_privilege('booking_api', 'public.appointments', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE') AS booking_api_table_access;

SELECT column_default, is_nullable
FROM information_schema.columns
WHERE table_schema='public' AND table_name='profiles'
  AND column_name='cancellation_notice_hours';
```

Management token hashes expire 30 days after appointment end and are removed on
cancellation or an owner terminal status transition. Expired hashes are pruned
opportunistically by the server-side rate limiter; they contain no raw token or
customer data.

## Pilot Smoke Checklist

- Anonymous catalog and availability return only approved fields; no appointment
  or customer identifiers/contact data are returned.
- Public booking rejects invalid/non-Israeli/mobile phone inputs and rate-limits
  the sixth same-minute request from one source/business bucket with HTTP 429.
- A valid test booking returns `BOOKED` and one 64-hex management token, but no
  appointment ID or customer phone. Open the fragment link and verify the safe
  appointment summary is correct.
- Before the cutoff, cancellation succeeds; the appointment remains with status
  `cancelled`, a timestamp, `cancelled_by='customer'`, and the optional reason.
  Availability returns the released slot; replaying the token cannot cancel again.
- Set a test business cutoff to 720 hours and verify an earlier appointment
  cannot be cancelled; verify equality/zero-hour semantics only on a disposable
  test booking, then restore the pilot setting.
- Owner setting updates, owner status transitions, and rescheduling use the
  authenticated RPC path. Confirm owner cancellation records `cancelled_by='owner'`
  and management links are revoked after terminal owner status changes.
- Confirm maintenance mode returns no-store 503s and the closed DB gate blocks
  direct Supabase RPC/table writes. No cancellation/Smart Fill message is sent.

## Isolated Test Lifecycle

The Phase 2A production proposal remains unchanged and data-bound. The isolated
harness makes a test-only transformed copy replacing only the exact approved
profile/appointment UUID bindings with synthetic equivalents, preserving the
same evidence and guard logic. It tests Phase 2A separately, including the active
write barrier and transaction rollback.

The Phase 2B transaction also revokes direct appointment-table privileges from
Supabase `service_role`; server appointment operations use the narrowly granted
`booking_api` RPC path. Superuser/DB-owner access remains an administrative
capability outside application authorization and must never be exposed to clients.

Phase 2B test path starts from a separate fresh copy of the synthetic current
baseline/evidence rows, applies the transformed Phase 2A migration, then the
reviewed Phase 2B cutover migration. Only after that migration replaces the
barrier atomically does a dedicated, network-isolated fixture loader insert the
Phase 2B synthetic business/customer/history set. Never disable the barrier or
grant broad appointment DML to load data. The existing `synthetic-seed.sql`
refuses to run if the barrier is present and remains unmodified in that respect.

The Phase 2B migration proposal exists locally but has not received independent
review or production approval. The one-command harness runs it only against an
isolated PostgreSQL database after static preflight. Plain PostgreSQL 17 tests
SQL constraints, functions, locks, and emulated RLS claims; it does not prove
Supabase Auth token validation, PostgREST RPC exposure, Edge/Next server
credential boundaries, or hosted Supabase role configuration. Those require a
later local Supabase integration suite.