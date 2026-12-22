# Pilot database release packet

Status: locally updated and exercised against disposable PostgreSQL; no hosted
database was accessed or changed. Compared against the supplied
`booking_hosted_schema_inventory_app_scope.txt` export (captured 2026-11-14).
It is a Markdown rendering of catalog metadata, not canonical SQL; escaped
function bodies were interpreted as evidence only, never executed.

## Evidence manifest

| Scope / marker | Supplied hosted evidence | Migration status |
|---|---|---|
| Customer Information (`20260930193000`) | 8/8 markers; exact columns/constraints and catalog implementation are present. Catalog matches the Customer Information predecessor shape. | Repository documentation claims Management API deployment, but no primary receipt was found. Do not infer or fabricate a history row. Exclude the historical file from the forward-only release workdir. |
| Public Booking Policy (`20260930220000`) | `cancellation_notice_hours` is integer, NOT NULL, default 24; validated 0..720 check and executor read boundary exist. Catalog is still the 9-column predecessor and does not select/return that value. | No ledger or deployment record. Whether applied and later reverted is unknown. Preserve the historical file and exclude it from the forward-only release workdir. |
| `public.public_booking_catalog(text)` ACL | Owner `booking_executor`, SECURITY DEFINER, `search_path=pg_catalog`, exact 9-column signature and expected slug/active-service filters. Direct EXECUTE entries include PUBLIC, anon, authenticated, booking_executor, and service_role. | Confirmed compatibility difference: PUBLIC makes `booking_api` effectively able to execute, while the old migration preflight rejects that state. A separate forward correction accepts only this observed ACL shape and removes PUBLIC/service_role. |
| Phase 2A/2B foundations | Export contains the expected Phase 2B roles, booking RPCs, profile executor SELECT RLS policy, pilot-write gate triggers, and validated appointment no-overlap/duration constraints. `btree_gist` 1.7 is installed. | Preserve these foundations; do not replay proposal SQL. The export is an app-scoped catalog capture, not deployment history. |
| Business Type and Admin | No business_type/status columns, corresponding guard functions/triggers, or platform-admin relations/functions occur in the exported scoped catalog. | Candidate migrations remain unrecorded due absent ledger; apply only after the catalog correction. |
| Trainer | No trainer tables, private registration-token relation, or trainer listing function occur in the exported scoped catalog. | Candidate migrations remain unrecorded due absent ledger; prerequisites include Business Type, Admin, Phase 2B, and installed `btree_gist`. |
| `supabase_migrations.schema_migrations` | Relation absent. | No exact migration versions can be read from the database. Do not fabricate ledger entries. |
| Export completeness / identity | Export header documents capture date and scope; Markdown rows escape function source and it is not a canonical dump. It does not establish project identity or deployment history. | Target identity must still be verified through the trusted Supabase control plane for any release approval. |

### Public Booking Policy migration compatibility and history

The hosted catalog RPC has the exact 9-column Customer Information output,
restricted owner/security/search-path and body filters expected as the source
for this change. The cancellation source column and validated constraint also
match. The confirmed difference is the ACL: direct EXECUTE grants include
PUBLIC and service_role, making the old migration's `booking_api` effective
privilege check fail and its PUBLIC-ACL preflight reject the hosted state.

The original `20260930220000` file remains unchanged. Its prior deployment
status cannot be resolved from schema shape because the migration ledger and
deployment record are absent. A separate forward migration,
`20261029110000_public_booking_policy_catalog_correction.sql`, is prepared
before Business Type in timestamp order. Its preflight is tied to the exact
observed predecessor signature and ACL; it uses `DROP FUNCTION` without
CASCADE, so any unreported database dependency aborts and rolls back. It
recreates the RPC with the cancellation field, removes PUBLIC/service_role
grants, retains anon/authenticated access, and verifies owner/security/search
path and privilege cleanup. It does not claim that the historical
`20260930220000` version was applied.

The known source hashes are recorded in
[PILOT-SCHEMA-BASELINE-RELEASE.md](./PILOT-SCHEMA-BASELINE-RELEASE.md). Do not
edit either September file or include it in a new CLI workdir: with no remote
history, `db push` treats every local migration as pending. The current
forward-only workdir contains six migrations: catalog correction, Business
Type, the Auth UID wrapper repair, Admin, Trainer MVP, and series listing. The
earlier five-migration rehearsal evidence predates the discovery that the
restored Production schema lacks `phase2_private.current_auth_uid()` and does
not replace the new six-migration rehearsal. No synthetic baseline entry is
created for historical migrations.

`Applied`/`Absent`/`Unknown` applies to migration status only when supported by
exact migration-version evidence plus a semantic schema comparison. A missing
marker above is evidence that the named object was reported absent, not proof
that a whole migration was never run. A matching object name is not proof that
the checked-in migration created it.

The later Production metadata query confirms that
`phase2_private.current_auth_uid()` is absent from the restored schema-only
archive. A forward-only repair migration,
`20261029130000_current_auth_uid_wrapper.sql`, now belongs after Business Type
and before Admin. It preserves the `auth.uid()` subject boundary and does not
create Auth users or alter role membership.

## Dependencies and ordered release package

Do not execute the Phase 2A or Phase 2B proposal SQL. They are review artifacts,
not versioned production migrations, and their preflights intentionally reject
already-installed objects. The additive migrations below are also not approved
for production execution by this packet.

| Order | Migration | Required gate before considering it | Disposition |
|---:|---|---|---|
| 0 | Preserve existing Phase 2A/2B booking infrastructure | Export verifies role/RPC/RLS/write-gate/constraint/extension foundations; deployment history remains outside the export. | Do not replay either proposal. |
| 1 | Exclude `20260930193000_business_customer_information.sql` | Schema matches; repository documentation claims Management API deployment, but no primary receipt was found. | Preserve unchanged; do not create a history row from the claim or replay the file. |
| 2 | Exclude `20260930220000_public_booking_policy.sql` | Historical status is unknown; supplied catalog is still the 9-column predecessor. | Preserve unchanged; exclude from the forward-only CLI workdir. |
| 3 | `20261029110000_public_booking_policy_catalog_correction.sql` | Preflight requires the exact hosted 9-column predecessor, cancellation source contract, executor RLS and observed five-entry ACL. Restrictive drop aborts safely on dependents. | Forward correction candidate; local isolated rehearsal required and included below. |
| 4 | `20261029120000_business_type.sql` | Export verifies Phase 2B functions/policies and appointment constraints; confirm correction postflight first. | Candidate after order 3. |
| 5 | `20261029130000_current_auth_uid_wrapper.sql` | Phase 2B and Business Type committed; `auth.uid()` exists; executor has no Auth schema USAGE; helper is absent. | Forward-only prerequisite repair, locally rehearsed on restored schema. |
| 6 | `20261029160000_platform_admin_mvp.sql` | Requires Business Type, Auth UID wrapper and 10-column catalog; creates Admin objects currently absent. | Candidate after order 5. |
| 7 | `20261030110000_trainer_sessions_mvp.sql` | Requires Phase 2B helpers/write gate, Business Type/Admin/Auth UID wrapper and `btree_gist`; Trainer objects are absent from export. | Candidate after order 6. |
| 8 | `20261030140000_trainer_series_listing.sql` | Requires Trainer tables and Auth UID wrapper; listing function is absent from export. | Candidate after order 7. |

This is the smallest candidate sequence consistent with the supplied markers,
not a claim that migrations are pending or authorization to apply them. The
customer-information migration and Phase 2A/2B foundations are not replay steps.
Every candidate migration must stop on any unexpected or partially present
objects.

### Forward-only migration history handling

Do not synthesize a historical ledger baseline. The supplied inventory reports
the migration-history relation absent, and the two September versions are not
proven executed. Build the isolated workdir described in
[PILOT-SCHEMA-BASELINE-RELEASE.md](./PILOT-SCHEMA-BASELINE-RELEASE.md), which
contains only the six reviewed forward migrations. Supabase CLI creates its
history table on first push and records successful migrations it actually runs;
the first push from that clean workdir cannot replay excluded historical
files. Never run `db push` from the repository root or use `--include-all`.

### Migration-history reconciliation

Do not mark historical versions applied unless their execution is established
by authoritative evidence and the full schema comparison. Do not create
fictional versions for Phase 2A/2B proposals. Until a separately approved
history reconciliation exists, use only the generated forward-only CLI workdir
in [PILOT-SCHEMA-BASELINE-RELEASE.md](./PILOT-SCHEMA-BASELINE-RELEASE.md).

## Rehearsal status: candidate sequence tested; full hosted clone not claimed

The correction has a synthetic contract fixture seeded from the hosted
inventory's exact catalog signature/body/security fields, profile source-column
definition/check, executor policy, role boundary, and observed direct grants.
It verifies both successful correction and a dependent-view failure: plain
`DROP FUNCTION` rejects the dependency and the transaction restores the
original function, grants, and temporary privileges. The Markdown inventory
was not executed or treated as a schema dump.

The full isolated harness separately exercises the synthetic Phase 2A/2B
foundation followed by Business Type, Admin, Trainer SQL/RLS, concurrency, and
HTTP API coverage. Those migrations consume a baseline with the corrected
10-column catalog contract. All tests are disposable and local. Together these
checks cover the intended order, but they are not a complete restore of every
hosted object: the export is Markdown, excludes Auth/storage system metadata
and unrelated grants, and contains no production row conditions. Do not claim a
full hosted-schema clone or apply Phase 2A/2B again.

A separately reviewed sanitized schema-only snapshot or restored staging
database is required only to claim a faithful full-schema release rehearsal.
It must omit customer, booking, and Auth records and include only synthetic
conditions needed for preflight tests. Review it for secrets and keep it outside
version control unless inclusion is explicitly approved.

## Release controls

### Preflight

1. Obtain a separate approval naming the project, operator, change window, and
   evidence destination. Verify the project/database identity from a trusted
   control plane; never infer it from a local link or public URL.
2. The supplied inventory already contains the catalog evidence for this
   comparison. Do not rerun it merely to duplicate this audit. Preserve the
   original export with project/database identity, operator/time, query hash,
   and approval reference. Its header does not identify a project, so verify
   that identity separately from the trusted control plane. No application,
   customer, appointment, Auth, or token records are needed.
3. If a psql-capable audit role is available, also run
   `read_only_schema_audit.sql` using the target-bound procedure in
   [README.md](./README.md); preserve the target/read-only evidence. This
   additional check is not a prerequisite when the SQL Editor inventory
   provides complete catalog visibility.
4. Reconcile each migration against the evidence manifest and release order
   above. Require explicit `Unknown` resolution before proceeding. No remote
   migration, ledger repair, grant, or write is authorized by the audit.
5. Confirm a current provider backup/PITR restore point and prove restoration
   to an isolated project/database. Record the restore point identifier and
   owner-approved recovery objective; do not test restoration over production.
6. Complete the accurate isolated rehearsal. Review SQL diffs, migration
   transactions/preflights, test output, application compatibility, and the
   deployment/maintenance plan. Obtain a separate production-change approval
   naming the exact migration hashes and versions.

### Apply and postflight (future, separately authorized)

Apply one reviewed migration at a time in the order above. Verify its
transaction completed, preserve output, and stop on the first failure or
unexpected notice/result; do not continue to downstream migrations. Do not
replay a migration or repair migration history as an error-recovery shortcut.

After each migration, run the matching read-only catalog assertions and compare
the resulting columns, constraints, indexes, functions, owners, grants, RLS,
triggers, and role memberships to the rehearsed expected state. Then run the
focused migration SQL tests against isolated staging. Before a pilot, verify
Admin authorization and initial-admin grant through the separately reviewed
operator process, keep the Phase 2B write gate closed until app/API smoke
checks pass, and verify booking/trainer capacity and cancellation behavior.
No customer or Auth rows belong in audit evidence.

### Recovery / rollback

- On a migration error before commit, stop. The migration's transaction should
  roll back; verify that no partial catalog change or temporary
  `booking_executor` membership/CREATE privilege remains before retrying.
  Never retry until the cause is understood and the full preflight passes.
- After commit, prefer a forward fix or disable the affected application
  feature/write gate under separate approval. Do not drop additive tables,
  functions, or audit history as a routine rollback; later records may depend
  on them, and dropping them can destroy evidence/data.
- If data integrity is threatened, stop writes and use the recorded recovery
  point only under the provider's approved recovery process. Restore first to
  an isolated target and validate; production restore or write remediation
  requires separate approval. Preserve logs and migration outputs.
- Re-enable pilot writes only after the owner-approved postflight checklist
  passes. An application rollback is not evidence that the database is safe.

## Validation evidence and remaining blockers

- `powershell.exe -NoProfile -File .phase2-test\validate-static.ps1` — PASS.
- `powershell.exe -NoProfile -File .phase2-test\run-tests.ps1 -TrainerApiIntegration`
  — PASS on local Docker PostgreSQL 17.6: Phase 2A/2B rollback/RLS and fixture
  checks; Business Type/Admin/Trainer SQL tests; DST; deadlock; five independent
  booking/trainer concurrency scenarios; and 3 real HTTP API tests over the
  isolated internal network/TLS. These cover barber and Trainer booking,
  tenant checks, conflicts/capacity, cancellation and token replay, as well as
  forged IP header rejection.
- Public Booking Policy minimum-contract success case — PASS, anonymous catalog
  returns 0/24/720-hour values; expected function owner and temporary privilege
  state verified; test transaction rolled back.
- Hosted ACL-shape correction rehearsal — PASS. The synthetic predecessor
  reproduced the inventory's PUBLIC/service_role grants, applied the new
  correction, verified the 10-column catalog and least-privilege EXECUTE ACL,
  and confirmed anonymous catalog results.
- Correction dependency recovery — PASS. A dependent synthetic view blocked
  `DROP FUNCTION` without CASCADE; transaction rollback preserved the old
  function, view, grants, and executor privilege state.
- Business Type/Admin/Trainer ordered SQL/RLS, concurrency, and Trainer HTTP
  API suite — PASS on the disposable Phase 2B baseline; no hosted database
  access.
- `public_booking_policy_reconciliation.sql` — PASS in the isolated harness
  after migration and against the missing-source-column fixture. The query
  reported the synthetic source column as integer/NOT NULL/default 24 with
  executor SELECT access, and correctly reported it absent in the drift case.
- Missing `profiles.cancellation_notice_hours` prerequisite case — PASS, the
  migration failed closed and rollback assertions verified no schema or
  temporary-privilege change.
- SQL Editor inventory query — PASS on disposable PostgreSQL for empty schema,
  complete and partial fingerprints, supplied Customer Information 8/8 and
  Public Booking Policy 3/5 marker shapes, missing Business Type/Admin/Trainer
  marker groups, and absent migration history. It reads only system catalogs.
- `git diff --check` — PASS.
- `npm run lint`, `npx tsc --noEmit --incremental false`, and `npm run build` —
  PASS.

Still blocked:

1. The project identity is not in the supplied export. Confirm target project
   and database from the trusted Supabase control plane; do not infer them from
   the export filename.
2. The hosted migration ledger is absent. The repository deployment note
   documents `20260930193000` as applied, but no deployment record resolves
   `20260930220000` or proves the status of other versioned candidates. Obtain
   the existing release/change records and exact historical SQL/hash for that
   policy version. Do not create a ledger entry from object fingerprints.
3. Before standard CLI migration execution, reconcile the empty baseline so
   `supabase db push` cannot replay the already-deployed Customer Information
   migration or the Phase 2A/2B proposals. Phase 2A/2B have no versioned
   migration records to invent. If historical policy status remains
   unprovable, an authorized database owner must approve a reviewed baseline
   disposition before using the CLI.
4. A tested isolated recovery point and separate explicit approval are
   required before hosted history repair or any migration write. Production
   application also requires a controlled change approval naming the reviewed
   version/hash/order; no deployment is authorized by this rehearsal.
5. A sanitized schema-only snapshot or authorized staging restore is needed
   only if release policy requires a complete hosted-equivalent rehearsal
   beyond the targeted contract and ordered synthetic-suite passes above.

Until these gates are met, leave hosted schema/history unchanged. The policy
migration's deployment status remains `Unknown`; later feature migrations are
not recorded in hosted history even though their defining objects are absent.
