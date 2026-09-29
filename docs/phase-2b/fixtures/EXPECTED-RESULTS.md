# Phase 2B Fixture Oracle

> **SYNTHETIC TEST DATA ONLY**  
> **DO NOT RUN AGAINST PRODUCTION**

This is the deterministic expected-results oracle for `synthetic-seed.sql`. No
fixture has been executed. All local labels are resolved using PostgreSQL's
`Asia/Jerusalem` timezone data in an isolated test database. Never put a manually
assumed UTC offset into expected values.

The seed requires a disposable Phase 2A/2B schema and two synthetic Auth owners.
It is not compatible with the production-bound, two-appointment Phase 2A proposal
as a bootstrap. See `README.md` before any future isolated test run.

## Synthetic Identities and Data Shape

| Fixture | Deterministic identity | Expected facts |
| --- | --- | --- |
| PLATFORM_ADMIN | `a0000000-0000-4000-8000-000000000003` | Synthetic Auth identity only in Phase 2B; has no owner membership. Admin grant/analytics are deferred to Phase 2C. |
| OWNER_A / BUSINESS_A | `a0000000-0000-4000-8000-000000000001` | Category metadata `barber`; 15-minute grid; Thursday 08:00-20:00; Friday/Saturday close at 13:00. |
| OWNER_B / BUSINESS_B | `a0000000-0000-4000-8000-000000000002` | Category metadata `nail_technician`; 20-minute grid; varied hours; Wednesday opens at 09:05 and closes at 12:05. |
| Services | Fixed `b000...` IDs in the seed | 20, 30, and 45 minutes at differing prices; `A_INACTIVE_30` is inactive. |
| Customers | 20 A records and 4 B records | Names are `SYNTHETIC CUSTOMER ...`; canonical E.164 test vectors are not real customer data. Notifications/network delivery are disabled in the isolated harness. |
| History | IDs in `f2b20000-0000-4000-8000-...` | Exactly 103 history rows: 99 completed, 3 cancelled, 1 no-show, across 24 synthetic customers. |
| Engine cases | IDs in `f2b20001-0000-4000-8000-...` | Exactly 7 extra rows: 5 scheduled, 2 cancelled. |

The 24 customer records have deterministic distinct IDs and a
`UNIQUE(profile_id, normalized_phone)` key. A01 and B01 deliberately share the
same normalized E.164 fixture value, but have different customer IDs and business
IDs; across all 24 records there are 23 distinct normalized numbers. Each
appointment references a customer from the same business and preserves its
booking-time name/phone snapshot. Fixture category labels live in test metadata
until the Phase 2C category migration exists.

The 103 history rows are generated from fixed anchors, fixed day intervals,
explicit irregular dates, fixed service IDs, and fixed local times. They are not
random. A01 has eight 21-day Thursday-evening haircut visits; A02 has six 28-day
Thursday-morning visits; A03 has one visit only; A20 has only cancellations; A05
has five completed visits plus one no-show. The other customers provide service,
weekday, time-window, overdue, not-yet-due, irregular, and long-duration profiles.

## Deterministic Cases

For each case, `INPUT` is the fixture state/request, `EXPECTED RESULT` is the
oracle, and `WHY` records the rule under test.

### Data and Availability

**TC-01 — Synthetic-only guard**  
**INPUT:** Run without `app.phase2b_fixture_mode = 'synthetic-only'`, or without
both fixed synthetic Auth IDs.  
**EXPECTED RESULT:** Seed aborts before inserting fixture rows.  
**WHY:** Prevent accidental use outside the explicitly prepared isolated database.

**TC-02 — Two tenant setup**  
**INPUT:** Seed with both synthetic owners provisioned.  
**EXPECTED RESULT:** Exactly two separate businesses/profiles exist, with
different hours and slot intervals.  
**WHY:** Tenant isolation and per-business scheduling must be testable.

**TC-03 — Active catalog**  
**INPUT:** Request BUSINESS_A's public catalog.  
**EXPECTED RESULT:** Active 20/30/45-minute services are listed; `A_INACTIVE_30`
is absent.  
**WHY:** Deactivated services remain historical references, not bookable offers.

**TC-04 — Opening-anchored 20-minute grid**  
**INPUT:** BUSINESS_B Wednesday, 20-minute service, 2026-10-07; hours 09:05-12:05.  
**EXPECTED RESULT:** Starts are exactly `09:05, 09:25, 09:45, 10:05, 10:25,
10:45, 11:05, 11:25, 11:45`, subject to appointment conflicts.  
**WHY:** The grid advances from 09:05, not midnight; each 20-minute service ends
by closing, including the final start at 11:45.

**TC-05 — Normal available slot**  
**INPUT:** BUSINESS_A, 2026-10-08 14:30, active 30-minute haircut.  
**EXPECTED RESULT:** Slot is available.  
**WHY:** Valid Thursday grid start, open hours, complete duration fit, and no
scenario appointment occupies this interval.

**TC-06 — Occupied slot**  
**INPUT:** BUSINESS_A, 2026-10-08 09:30; a 45-minute scheduled appointment occupies
09:30-10:15.  
**EXPECTED RESULT:** The overlapping 30-minute request is rejected as unavailable.  
**WHY:** Scheduled appointments block their full interval, not just their start.

**TC-07 — Cancelled capacity**  
**INPUT:** BUSINESS_A, 2026-10-08 11:00; the fixture row at that start is cancelled.  
**EXPECTED RESULT:** A valid active service may claim the released interval.  
**WHY:** Cancelled history is retained but excluded from blocking capacity.

**TC-08 — Back-to-back appointments**  
**INPUT:** BUSINESS_A has 12:00-12:30 scheduled and 12:30-12:50 scheduled.  
**EXPECTED RESULT:** Both fixture rows coexist; a new overlap is not implied.  
**WHY:** Half-open `[start,end)` capacity allows exact adjacency.

**TC-09 — Partial overlap**  
**INPUT:** Request BUSINESS_A 2026-10-08 10:00 for 20 minutes against 09:30-10:15.  
**EXPECTED RESULT:** `SLOT_CONFLICT`; no appointment is inserted.  
**WHY:** The request overlaps the final 15 minutes of the existing appointment.

**TC-10 — Contained overlap**  
**INPUT:** Request BUSINESS_A 2026-10-08 09:45 for 20 minutes against 09:30-10:15.  
**EXPECTED RESULT:** `SLOT_CONFLICT`; no appointment is inserted.  
**WHY:** The requested interval is wholly contained inside the blocking interval.

**TC-11 — Exact closing fit**  
**INPUT:** BUSINESS_A Friday 2026-10-09, 45-minute service at 12:15, closing 13:00.  
**EXPECTED RESULT:** The seeded appointment ends exactly at 13:00 and is valid.  
**WHY:** Ending exactly at closing is allowed.

**TC-12 — Insufficient remaining time**  
**INPUT:** BUSINESS_A Friday 2026-10-16, request a 45-minute service at 12:30,
closing 13:00.  
**EXPECTED RESULT:** `invalid_slot`; no appointment is inserted.  
**WHY:** The full duration would extend beyond closing.

**TC-13 — Off-grid start**  
**INPUT:** BUSINESS_A Thursday request 10:07 with a 20-minute service.  
**EXPECTED RESULT:** `invalid_slot`, even if the interval is otherwise empty.  
**WHY:** BUSINESS_A's 15-minute grid is anchored at 08:00.

**TC-14 — Inactive service**  
**INPUT:** BUSINESS_A requests `A_INACTIVE_30` at an otherwise valid free slot.  
**EXPECTED RESULT:** Service is absent from catalog and booking returns
`invalid_service`.  
**WHY:** Inactive services are not publicly bookable.

**TC-15 — Same instant, separate businesses**  
**INPUT:** BUSINESS_A and BUSINESS_B each request 2026-10-15 13:45 local.  
**EXPECTED RESULT:** Both bookings are valid independently.  
**WHY:** Both grids include the start, both businesses are open, and capacity is
scoped by business rather than globally.

**TC-16 — Deterministic history cardinality**  
**INPUT:** Seed the fixture.  
**EXPECTED RESULT:** Exactly 103 history rows and 24 business-scoped customer
records sharing 23 synthetic normalized phone keys; 99 completed, 3 cancelled,
and 1 no-show.
**WHY:** The history must be substantial, deterministic, and status-diverse.

### Smart Fill Ranking Ground Truth

Scenario: CUSTOMER_A20's cancelled 30-minute haircut releases BUSINESS_A on
Thursday 2026-10-01 at 17:30. Rank completed history for a 30-minute haircut.
Eligibility requires the same business, at least one completed visit, a usual
service supported by at least two completed visits that fits the released
30-minute interval, and a score of at least 3. No-show/cancelled rows do not count
as completed history. Time windows are morning before 12:00, afternoon 12:00-16:00,
and evening 16:00 onward. Due means the slot date is on or after last completed
visit plus median gap, and frequency is only scored with at least three completed
visits. Weekday/time preferences require a unique observed mode. Repeat means at
least two completed visits. Scores: due +3, matching service +2, weekday +2,
time-window +2, repeat +1. Order ties by customer key ascending.

**TC-17 — Ranking oracle**  
**INPUT:** The cancelled opening above and synthetic history.  
**EXPECTED RESULT:** Candidates and exact scores:

| Rank | Customer | Due | Service match | Weekday match | Time match | Repeat | Score | Explanation |
| --- | --- | --- | --- | --- | --- | --- | ---: | --- |
| 1 | A01 | Yes | Yes | Yes | Yes | Yes | 10 | Eight 21-day Thursday-evening haircut visits. |
| 2 | A02 | Yes | Yes | Yes | No | Yes | 8 | Six 28-day Thursday-morning haircut visits; due on slot date. |
| 3 | A05 | Yes | Yes | Yes | No | Yes | 8 | Five 21-day Thursday haircut visits; the no-show is not counted as a completed visit. |
| 4 | A18 | Yes | Yes | Yes | No | Yes | 8 | Four 21-day Thursday haircut visits; overdue. |
| 5 | A04 | Yes | No | Yes | No | Yes | 6 | Repeated Thursday beard service fits the duration, but differs from haircut. |
| 6 | A14 | Yes | Yes | No | No | Yes | 6 | Four 60-day haircut visits; overdue; no unique weekday preference. |
| 7 | A07 | No | Yes | No | Yes | Yes | 5 | Wednesday-evening haircut customer, not due until after the slot date. |
| 8 | A09 | No | Yes | No | Yes | Yes | 5 | Monday-evening haircut customer, not due until after the slot date. |
| 9 | A10 | No | No | Yes | No | Yes | 3 | Thursday-afternoon beard customer; not yet due. |
| 10 | A11 | No | Yes | No | No | Yes | 3 | Irregular customer; weekday and time modes have no unique winner. |

Customers A03 and A16 have only one completed visit, so frequency, usual service,
and preferences are unknown; they score zero and are excluded. A06, A15, and A17
score below 3. A08, A12, A13, and A19's usual 45-minute service does not fit the
released 30-minute interval. A20 has cancellations but no completed history and
is excluded. All BUSINESS_B customers are excluded from BUSINESS_A candidates.  
**WHY:** This table is the explicit oracle for explainable ranking and prevents
subjective ranking tests.

### Security, Concurrency, and Status

**TC-18 — Anonymous appointment enumeration**  
**INPUT:** `anon` selects from `public.appointments` or attempts to discover
candidate/customer fields through the public API.  
**EXPECTED RESULT:** Base-table access is denied; no appointment or customer data
is returned.  
**WHY:** Public access is limited to safe catalog/availability/booking functions.

**TC-19 — Availability privacy**  
**INPUT:** Anonymous request for any fixture business/date/service availability.  
**EXPECTED RESULT:** Only valid start instants/local labels are returned; no
customer names, phones, appointment IDs, history, or owner-private data.  
**WHY:** Availability must not enumerate occupied appointments.

**TC-20 — Cross-owner isolation**  
**INPUT:** Authenticate as OWNER_A; read/mutate BUSINESS_B or use a BUSINESS_B
appointment/service ID in every owner operation.  
**EXPECTED RESULT:** No BUSINESS_B private row/data is returned or changed;
operation returns a safe authorization/not-found result.  
**WHY:** `auth.uid()` and database authorization, not client filters, define scope.

**TC-21 — Spoofed booking fields**  
**INPUT:** Tamper with duration, `end_time`, status, profile ID, or a service ID
belonging to the other business.  
**EXPECTED RESULT:** Client-controlled derived fields are ignored/not accepted;
foreign service relationship is rejected; stored values come from DB service and
business rows.  
**WHY:** Browser payload is not booking authority.

**TC-22 — Booking versus booking**  
**INPUT:** Two independent sessions concurrently claim the one free
BUSINESS_A 2026-10-08 14:30 slot for overlapping intervals.  
**EXPECTED RESULT:** Exactly one returns `BOOKED`, exactly one returns `SLOT_CONFLICT`,
and exactly one blocking appointment exists after both transactions finish.  
**WHY:** The exclusion constraint is final authority, not prior availability.

**TC-23 — Booking versus reschedule**  
**INPUT:** One session books a free slot while another reschedules a scheduled
appointment to overlapping capacity.  
**EXPECTED RESULT:** At most one conflicting mutation commits; loser gets a safe
conflict result; no overlap remains.  
**WHY:** Both operations use the same locks, validator, and exclusion constraint.

**TC-24 — Booking versus cancellation**  
**INPUT:** One session cancels the scheduled appointment at 11:00 while another
books its released interval.  
**EXPECTED RESULT:** Transactions serialize through row/constraint behavior; the
final state has cancelled history plus at most one blocking replacement.  
**WHY:** Cancellation releases capacity without deleting or reactivating history.

**TC-25 — Scheduled creation and allowed status transitions**  
**INPUT:** Create a valid public booking using a Jerusalem-local date/time label;
as its owner transition it separately to completed, cancelled, and no_show in
isolated cases.  
**EXPECTED RESULT:** New status is scheduled; each allowed transition succeeds
once; cancellation releases the interval and preserves its original snapshots.  
**WHY:** Status changes are owner-authorized and atomic.

**TC-26 — Forbidden status transitions**  
**INPUT:** Attempt transitions from completed, cancelled, or no_show; attempt
cancelled-to-scheduled reactivation; attempt any public status mutation.  
**EXPECTED RESULT:** Every operation is rejected and stored rows remain unchanged.  
**WHY:** No reactivation or public status mutation is in Phase 2.

### Timezone and Failure Cases

**TC-27 — Normal winter and summer labels**  
**INPUT:** Generate ordinary local dates in winter and summer using PostgreSQL's
installed `Asia/Jerusalem` rules.  
**EXPECTED RESULT:** A valid local label resolves uniquely; returned labels match
the requested Jerusalem wall time.  
**WHY:** The test checks seasonal rules without hardcoded UTC offsets.

**TC-28 — DST transition labels**  
**INPUT:** Submit explicit local date/time labels. In the isolated PostgreSQL
test, discover 2026 timezone transitions by
comparing consecutive UTC instants converted with `AT TIME ZONE 'Asia/Jerusalem'`.
Derive a wall label inside the resulting gap and one inside any repeated range.  
**EXPECTED RESULT:** Gap label has zero matching instants; repeated label has more
than one. Availability omits both; direct booking/reschedule rejects both,
including requests supplying either repeated instant.  
**WHY:** PostgreSQL tzdata, not guessed offsets or implicit cast behavior, defines
the test oracle. If rules expose no such transition in the selected period, report
that database/tzdata version and select a transition discovered by the same method.

**TC-29 — Ambiguous/nonexistent opening or closing**  
**INPUT:** Build isolated schedules whose opening or closing label is one of the
database-discovered ambiguous/nonexistent labels.  
**EXPECTED RESULT:** The affected opening window returns no slots; booking and
rescheduling fail closed.  
**WHY:** Boundary ambiguity must not silently shift the business schedule.

**TC-30 — Invalid business and service**  
**INPUT:** Unknown slug, missing service ID, service from the other business, and
inactive service.  
**EXPECTED RESULT:** Safe `not_found`/`invalid_service` result; no appointment
created and no cross-business data disclosed.  
**WHY:** Business/service relationship is resolved and enforced server-side.

**TC-31 — Stale availability/database conflict**  
**INPUT:** Obtain a free slot, then have another transaction occupy it before
submitting the original request.  
**EXPECTED RESULT:** `SLOT_CONFLICT`; UI can refresh; raw SQLSTATE/detail is not
exposed.  
**WHY:** Availability responses are advisory and can become stale.

**TC-32 — Transaction rollback**  
**INPUT:** Inject a failure after the test booking insert but before transaction
completion in the disposable harness.  
**EXPECTED RESULT:** No partial appointment/status/snapshot change remains.  
**WHY:** Booking and any associated writes are atomic.

**TC-33 — Fixture cardinality and determinism**  
**INPUT:** Run the seed once in a fresh isolated database, then try to run it again.  
**EXPECTED RESULT:** First run commits 2 businesses, 7 services, 24 identities,
103 history rows and 7 engine rows. Second run is refused before overwriting.  
**WHY:** Fixed IDs and assertions make the test dataset reproducible and safe.

### Customer Identity and Domain Boundaries

**TC-34 — Repeat phone within one business**  
**INPUT:** Resolve/create the same canonical phone twice for BUSINESS_A.  
**EXPECTED RESULT:** Both calls resolve to customer A01's one customer ID; no
second row is inserted, and the existing canonical name/profile is unchanged.  
**WHY:** `UNIQUE(profile_id, normalized_phone)` serializes a business-scoped
contact key; anonymous booking is not an identity-profile update operation.

**TC-35 — Same phone across businesses**  
**INPUT:** A01 in BUSINESS_A and B01 in BUSINESS_B use the same canonical fixture
phone.  
**EXPECTED RESULT:** Two customer records with different IDs and different
`profile_id` values coexist; both retain the same `normalized_phone`.  
**WHY:** Uniqueness is tenant-scoped, never global.

**TC-36 — Cross-business same-phone privacy**  
**INPUT:** Authenticate as OWNER_A and query or mutate B01 by its customer ID or
the shared phone.  
**EXPECTED RESULT:** No BUSINESS_B customer data is returned or changed.  
**WHY:** RLS and owner operations scope by business ID, not by phone equality.

**TC-37 — Anonymous booking is not a customer lookup**  
**INPUT:** Anonymous booking submits A01's existing phone to a valid public slot.  
**EXPECTED RESULT:** A generic booking result is returned; no existing customer
ID, name, history, or existence signal is returned.  
**WHY:** The submitted contact is input for booking only, not authorization to
read the customer table.

**TC-38 — Anonymous booking cannot overwrite customer identity**  
**INPUT:** A request uses A01's phone but supplies a different booking name.  
**EXPECTED RESULT:** The appointment stores the submitted booking-time name and
canonical phone snapshots; A01's established customer name/profile is unchanged.  
**WHY:** Appointment snapshots and canonical contact profile have distinct roles.

**TC-39 — Israeli mobile normalization**  
**INPUT:** Test vectors for national `050-000-0001`, national `0500000001`,
international `+972-50-000-0001`, and international digits `972500000001`; then
try a landline and a foreign number.  
**EXPECTED RESULT:** The four supported mobile forms normalize to the same
`+972500000001`; landline and foreign numbers are rejected.  
**WHY:** A pinned libphonenumber-based implementation, not ad-hoc replacement,
defines parsing. Outbound communication remains disabled for all test vectors.

**TC-40 — Appointment snapshots survive customer edits**  
**INPUT:** Change the synthetic customer display name after appointments exist.  
**EXPECTED RESULT:** Existing appointment snapshot values remain byte-for-byte
unchanged; history links still point to the same business-scoped customer ID.  
**WHY:** Canonical customer state must not rewrite historical booking facts.

**TC-41 — Platform admin is separate**  
**INPUT:** Use PLATFORM_ADMIN for owner-scoped operations; use OWNER_A for a
platform-admin operation.  
**EXPECTED RESULT:** Both are denied unless each actor independently receives the
corresponding trusted grant/membership in the relevant test phase. The Phase 2B
fixture alone grants neither admin authority nor business membership to the admin.  
**WHY:** Authentication identity alone does not imply owner or platform-admin role;
admin registry/analytics are Phase 2C.

**TC-42 — Missing or closed hours**  
**INPUT:** Query a business/date whose weekday key is absent, null, or explicitly
`is_open: false`.  
**EXPECTED RESULT:** No slots; create/reschedule returns `OUTSIDE_HOURS`.  
**WHY:** Missing and closed hours mean closed; there is no legacy fallback.

**TC-43 — Incomplete or invalid configured hours**  
**INPUT:** In an isolated corruption/validation fixture, present an open day with
missing/invalid boundaries, reversed times, or an overnight interval.  
**EXPECTED RESULT:** Availability returns no slots and booking fails closed with
`OUTSIDE_HOURS`; malformed writes are rejected by the existing Phase 2A check.  
**WHY:** Invalid schedule data must never be interpreted as open.

**TC-44 — Duration extends past closing**  
**INPUT:** Request an active 45-minute service at BUSINESS_A Friday 12:30,
closing 13:00.  
**EXPECTED RESULT:** `OUTSIDE_HOURS`; no appointment is inserted.  
**WHY:** The complete elapsed service duration must fit.

**TC-45 — Blocking statuses**  
**INPUT:** Try an overlapping booking against each of scheduled, completed, and
no_show appointments; separately try against a cancelled appointment.  
**EXPECTED RESULT:** The first three produce `SLOT_CONFLICT`; cancelled capacity
can be reused subject to all other validations.  
**WHY:** The Phase 2A exclusion predicate excludes only cancelled rows.

**TC-46 — Past creation and rescheduling**  
**INPUT:** Submit a local date/time before database current time to public create,
then to owner reschedule.  
**EXPECTED RESULT:** Both return `PAST_APPOINTMENT`; no row changes.  
**WHY:** Database time is authoritative, including after lock waits.

**TC-47 — Server-derived duration and price**  
**INPUT:** Inspect the public-create signature and book a 20-minute service with
its current price.  
**EXPECTED RESULT:** The signature has no duration/end/status/price/customer-ID
arguments; stored end, duration snapshot, scheduled status, and price snapshot
come from the database service row.  
**WHY:** Derived booking values are not client-controlled.

**TC-48 — Direct owner customer mutation denied**  
**INPUT:** Authenticated owner attempts direct INSERT/UPDATE/DELETE on
`public.customers`.  
**EXPECTED RESULT:** Direct mutation is denied; owner can SELECT only contacts in
their own business.  
**WHY:** Contact identity changes only through reviewed trusted operations; no
unapproved customer profile-edit or erasure path is introduced.

**TC-49 — Gap/fold submitted as local wall time**  
**INPUT:** Submit PostgreSQL-discovered nonexistent and ambiguous local labels to
`booking_create` and owner reschedule as `date + time`, not as a normalized instant.  
**EXPECTED RESULT:** `INVALID_START`; neither operation inserts or changes a row.  
**WHY:** Civil labels reach the database intact and must resolve to exactly one
instant before slot validation.

**TC-50 — Appointment response contains no customer record identity**  
**INPUT:** Complete an anonymous booking using an existing business-scoped phone.  
**EXPECTED RESULT:** `BOOKED` only; no `customer_id`, existing name, customer
existence flag, or history is returned.  
**WHY:** Booking input is not permission to retrieve a contact record.

**TC-51 — Invalid/non-finite prices**  
**INPUT:** In the isolated DB, attempt service prices and appointment snapshots
of `-1`, `NaN`, `Infinity`, and `-Infinity`.  
**EXPECTED RESULT:** Every service-price and non-NULL snapshot write is rejected;
existing history is not normalized.  
**WHY:** New bookings and price metrics require finite, nonnegative authoritative
service prices; unknown historical snapshots remain NULL.

## Concurrency Session Recipe (Specification Only)

Do not run this against production. In a disposable test database, ensure exactly
one free BUSINESS_A slot at 2026-10-08 14:30. Prepare two independent database
sessions with separate valid booking payloads for that same slot. Release both
requests from a test barrier at the same time. Assert one `BOOKED`, one
`SLOT_CONFLICT`, and exactly one blocking appointment afterward. Repeat
for booking-vs-reschedule and booking-vs-cancellation using the overlapping
interval cases above. A prior availability response must not decide either race.