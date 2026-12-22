# Isolated Phase 2 Test Harness

> **LOCAL DISPOSABLE TEST HARNESS ONLY**  
> **NEVER TARGET PRODUCTION OR REMOTE DATABASES**

This directory provides a PostgreSQL 17.6-only test environment exercised only
against a disposable local Docker database. No Supabase/live database has been
targeted. The compose service uses `network_mode: none`, publishes no ports, has
only a disposable volume, and mounts the repository read-only. Synthetic phone
vectors have no delivery path.

## Single Future Command

From the repository root, after the Phase 2B migration proposal and assertions
are reviewed and present:

```powershell
powershell.exe -NoProfile -File .phase2-test/run-tests.ps1
```

This command runs under Windows PowerShell 5.1. PowerShell 7 users may use
`pwsh -NoProfile -File .phase2-test/run-tests.ps1` instead.

To include the real barber and Trainer booking and cancellation HTTP tests,
run the same command with `-TrainerApiIntegration`. This optional profile builds
an image using the Node base image and `npm ci`, which may contact registries.
At runtime its containers use an internal Docker network with no published
ports, and the application connects to the disposable database over verified
TLS. It does not use hosted database credentials.

The script first runs static validation and checks that no external database URL
is set, that the Phase 2A production proposal is unchanged, and that Docker
uses only the standard `default` or `desktop-linux` context with an explicitly
recognized local engine socket and checks that the daemon platform matches the
local engine. Merely using an `npipe://` or `unix://` scheme is not accepted
as proof of locality. It rejects Docker/Compose endpoint and
project overrides and disables Compose's automatic `.env` loading before any
Compose command. It then uses
a random `phase2-local-<id>` Compose project name, runs the schema/rollback/RLS/
DST/concurrency suite, prints results, and removes only that run's disposable
container and volume, including if container startup fails partway through. It
also removes only that run's generated transform directory and restores any
pre-existing `PHASE2_RUN_ID`. It never reads project `.env` files or connects
to Supabase.

The Phase 2B proposal now exists locally, but it is AUTHOR/REVIEW ONLY. The local
Docker runner may be used only after the SQL receives independent review and
separate explicit execution approval. Supabase staging and deployment checks are
separate gates and are not prerequisites for these disposable local tests. The
runner has no remote DB option and never connects to the live project.

The runner also forces a synthetic deadlock between a booking and an owner
reschedule, verifies that PostgreSQL recorded the deadlock, and asserts that
the reschedule returns `SLOT_CONFLICT` without changing the appointment. A
test-only trigger and coordination locks force the victim; they are removed
before the ordinary concurrency tests. This covers the exception handler but
does not prove that every naturally observed `INTERNAL_ERROR` was a deadlock.
Before the handler is fixed, `-DiagnoseUnfixedDeadlock` temporarily instruments
the function in the disposable database to assert SQLSTATE `40P01` and the
original `INTERNAL_ERROR` response. It restores the function afterward and is
not expected to pass once the handler is fixed.

The SQL assertions also exercise each allowed owner status transition,
rejection of terminal-status reactivation, and cross-owner transition and
reschedule attempts. They verify rejected cross-tenant operations leave the
synthetic appointment rows unchanged.

The Phase 2B run also verifies weekly-hours owner authorization against real
PostgreSQL RLS. A synthetic owner changes a valid schedule, malformed schedules
and cross-tenant/anonymous updates are rejected, and an independent database
connection confirms the saved schedule changes anonymous public slot results.
These checks use only the disposable `phase2b_test` database and fixture users.

## Lifecycle and Database Separation

The harness uses seven isolated databases inside the same throwaway PostgreSQL
container:

1. `phase2a_pass`: current synthetic baseline and only the two synthetic
   Phase 2A evidence appointments plus the explicitly bound synthetic orphan;
   apply the test-only transformed copy of Phase 2A and assert the successful
   constraints, grants, RLS, status normalization, restrictive FKs, extension,
   and active write barrier.
2. `phase2a_extra_appointment`: same baseline plus one unbound synthetic row;
   exact evidence guard must fail and transaction rollback assertions must pass.
3. `phase2a_extra_orphan`: same baseline plus one additional synthetic orphan;
   guarded profile-deletion gate must fail and all rows/schema must roll back.
4. `phase2b_test`: fresh current synthetic baseline and evidence rows; apply the
   exact test-only transformed Phase 2A copy and verify the barrier; apply the
   three synthetic Auth IDs; apply a Phase 2B-only synthetic `service_role`
   appointment grant; apply the reviewed Phase 2B migration which must
   replace the barrier atomically; only then load
   `docs/phase-2b/fixtures/synthetic-seed.sql`; run customer, booking, RLS,
   timezone and concurrency assertions. Finally apply the Phase 1 business type
   migration and verify barber compatibility plus the trainer write guard; then
   apply `20261029160000_platform_admin_mvp.sql` and verify admin authorization,
   owner business creation, activation controls, audit logging, denied non-admin
   access, and suspended-business booking rejection. All new fixture data rolls
   back in its test transaction. Apply `20261030110000_trainer_sessions_mvp.sql`
   followed by `20261030140000_trainer_series_listing.sql`, then run
   `trainer_sessions_mvp.sql` and use independent sessions to race for the last
   group seat and race capacity reduction against a registration. The tests also
   cover attended-seat occupancy, series retry idempotency, tenant-scoped series
   listing, and cross-tenant registration reads.

5. `phase2b_privilege_drift`: same Phase 2A state plus an inherited
   `service_role` appointment grant. Phase 2B must fail its least-privilege
   audit and roll back, retaining the Phase 2A barrier/schema/data.
6. `phase2b_custom_role_drift`: same Phase 2A state plus direct appointment DML
   granted to an unreviewed custom role. Migration must identify the role and
   fail without revoking its grant.
7. `phase2b_membership_drift`: same Phase 2A state plus a NOINHERIT role that can
   `SET ROLE authenticated`. Migration must detect the transitive membership and
   fail before removing the barrier.
The Phase 2A transformation preserves the proposal's logical gates and SQL
operations but replaces its profile/appointment bindings and history values
(status, timestamps, labels, and evidence reference) with synthetic fixture
data in a generated `.work` copy. Static validation executes the transformer
and verifies that production-bound UUIDs, timestamps, evidence references, and
human-evidence comments are not copied into the test migration. The tracked
production-bound file under `docs/phase-2a/` is never edited. Failure cases run
against separate fresh databases so a failed precondition cannot mask another.

The seed retains its synthetic session marker and refuses to run while the
Phase 2A write barrier exists. No harness step disables the barrier, changes
production roles, or grants broad appointment DML. Phase 2A's exclusion behavior
is also probed on a separate temporary test table, not by bypassing the
appointments barrier. Phase 2B history is loaded only after its reviewed
transaction atomically replaces that barrier with protected mutations.

## Exact Docker Target

- Image: `postgres:17.6-bookworm`.
- No host port bindings; `docker compose exec` uses the container's local socket.
- `network_mode: none`; no remote database host is configurable.
- Source mounts for `docs/`, `supabase/`, and `.phase2-test/` are read-only; the
   only persistent Docker volume belongs to the unique Compose project.
- Credentials: local `trust` authentication inside this no-network disposable
   container only; `anon`, `authenticated`, `authenticator`, `service_role`, and
   `phase2_test` are synthetic. Phase 2B creates `booking_api` and
   `booking_executor`; no production credentials are used.
- Reset/teardown: the runner uses `down --volumes --remove-orphans` only after
  creating and validating a unique `phase2-local-<12 hex>` project identity.

Plain PostgreSQL covers SQL constraints, transactions, role grants, policies,
`auth.uid()` claim emulation, timezone rules, and independent database sessions.
It does not prove Supabase Auth token validation, PostgREST schema exposure/JWT
role switching, hosted Supabase grants/default privileges, Edge/Next.js server
credential isolation, or deployment networking. Verify those in Supabase
staging as staging/deployment gates; verify pooler configuration and TLS only as
deployment gates. None is a prerequisite or part of this local Docker harness,
and no live Supabase test is part of this harness.