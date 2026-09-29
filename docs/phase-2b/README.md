# Phase 2B: Authoritative Booking and Business-Scoped Customers

Status: local design/test artifacts only. No Phase 2B migration has been
executed or approved for production. Phase 2B depends on the separately reviewed
Phase 2A foundation. Do not run SQL from this directory against production.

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

Business category, platform-admin authorization, and platform-activity analytics
are Phase 2C concerns; they are not prerequisites for safe booking and must not
expand Phase 2A/2B. The synthetic fixture metadata labels BUSINESS_A as `barber`
and BUSINESS_B as `nail_technician` so later category tests have stable inputs.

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

- `public.public_booking_catalog(text)` returns only business display fields and
  active service cards; `public.public_available_slots(text,uuid,date)` returns
  `(start_at, local_label)` only. Both are callable by `anon`/`authenticated`.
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
  token in the URL fragment; only its SHA-256 hash is stored. The Route Handler
  accepts the raw token in a POST body and returns no appointment ID or customer
  phone.
- `phase2_private.create_appointment(...)` is the shared insertion primitive for
  normal booking and future trusted Smart Fill claims. Private validation and
  customer-resolution helpers are not PostgREST-exposed and have no app-role
  EXECUTE grants.

Public creation passes through a Next.js Route Handler. It parses the raw phone
with the pinned libphonenumber implementation, then calls `booking_create` using
a server-only, least-privileged database role (`booking_api`) granted execute on
that one operation and no table access or `BYPASSRLS`. The migration proposes a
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
authenticated JWT and check `auth.uid()` in the database.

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
appointment cannot be cancelled again. Booking-management messages are not sent
automatically; the customer receives a copyable link after booking.

The atomic `INSERT ... ON CONFLICT DO NOTHING` customer resolution is retained;
it does not return a different code or payload when the contact already exists.
However, the insert-vs-conflict path may have measurably different latency; this
is a residual customer-existence timing side-channel. Do
not claim constant-time behavior or use this API as a customer lookup. Before the
trusted route is exposed, add rate limits/abuse protection by source and business
(and, if useful, a keyed non-reversible rate-limit bucket for the canonical
phone); do not log or return the normalized phone/existence result. For the same
booking outcome, new and existing contacts must receive identical public status,
body, and error mapping. Keep the atomic SQL resolution unchanged unless later
measurement demonstrates a safe improvement.

Database mutation result codes are stable values: `BOOKED`, `BUSINESS_NOT_FOUND`,
`SERVICE_NOT_FOUND`, `SERVICE_INACTIVE`, `INVALID_LOCAL_DATE`, `INVALID_START`,
`OUTSIDE_HOURS`, `OFF_GRID`, `PAST_APPOINTMENT`, `SLOT_CONFLICT`, `INVALID_PHONE`,
`INVALID_CUSTOMER`, `UNAUTHORIZED`, `INVALID_STATUS_TRANSITION`,
`RESCHEDULED`, `UPDATED`, and `INTERNAL_ERROR`. The Next.js route maps
`SLOT_CONFLICT` to the customer-safe “This appointment is no longer available.”
It must never pass raw database exception text to a client.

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

## Phase 2C: Business Taxonomy, Platform Admin, and Analytics

Keep these out of Phase 2B unless an implementation dependency is demonstrated.

- Add a controlled primary business category, initially `barber` and
  `nail_technician`, with extensible taxonomy values for later appointment-based
  categories. Never infer it from the display name or service list.
- Add trusted platform-admin grants separate from owner identity/membership.
  No client-controlled `is_admin`; owner never implies admin and admin never
  implies ownership. Use a server/database-verified allowlist/registry and narrow
  aggregate analytics operations, not `SELECT *` over tenant PII.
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