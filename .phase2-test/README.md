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
pwsh -NoProfile -File .phase2-test/run-tests.ps1
```

The script first runs static validation and checks that no external database URL
is set, that the Phase 2A production proposal is unchanged, and that Docker uses
a local named pipe/Unix socket. It refuses remote Docker contexts. It then uses
a random `phase2-local-<id>` Compose project name, runs the schema/rollback/RLS/
DST/concurrency suite, prints results, and removes only that run's disposable
container and volume. It never reads project `.env` files or connects to
Supabase.

The Phase 2B proposal now exists locally, but it is AUTHOR/REVIEW ONLY. Do not run
the one-command runner until the SQL receives independent review, its role and
pooler assumptions pass local-Supabase verification, and a separate execution
approval is given. The runner has no remote DB option and never connects to the
live project.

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
   exact test-only transformed Phase 2A copy and verify the barrier; provision
   three synthetic Auth IDs; apply a Phase 2B-only synthetic `service_role`
   appointment grant; apply the reviewed Phase 2B migration which must
   replace the barrier atomically; only then load
   `docs/phase-2b/fixtures/synthetic-seed.sql`; run customer, booking, RLS,
   timezone and concurrency assertions.

5. `phase2b_privilege_drift`: same Phase 2A state plus an inherited
   `service_role` appointment grant. Phase 2B must fail its least-privilege
   audit and roll back, retaining the Phase 2A barrier/schema/data.
6. `phase2b_custom_role_drift`: same Phase 2A state plus direct appointment DML
   granted to an unreviewed custom role. Migration must identify the role and
   fail without revoking its grant.
7. `phase2b_membership_drift`: same Phase 2A state plus a NOINHERIT role that can
   `SET ROLE authenticated`. Migration must detect the transitive membership and
   fail before removing the barrier.
The Phase 2A transformation changes only its three UUID bindings in a generated
`.work` copy. It preserves every logical gate and SQL statement; the tracked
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
credential isolation, or deployment networking. Those remain a later local
Supabase integration gate; no live Supabase test is part of this harness.