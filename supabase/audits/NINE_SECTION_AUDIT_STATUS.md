# Nine-section audit status

Status date: 2026-12-06. This is local repository evidence only; it does not
establish the state of Supabase Production or Staging.

## Evidence matrix

| # | Audit section | Verified Local | Unknown Hosted | Blocked |
|---:|---|---|---|---|
| 1 | Phase 2A foundation | Static/disposable/Postgres harness passed. | Current hosted object definitions and migration history. | Operator-approved hosted audit and canonical baseline restore. |
| 2 | Phase 2B booking | Static/disposable/real local Auth/PostgREST passed. | Current hosted roles, RPCs, policies, and grants. | Operator-approved hosted audit and canonical baseline restore. |
| 3 | Barber booking | Unit and route artifacts exist; static local safety contract passed. | Hosted catalog, RPC, and grant state. | Real PostgREST/Auth/RLS HTTP workflow execution: Docker daemon is not running. |
| 4 | Customer information | Supplied inventory reports 8/8 markers, but it is preserved as supplied evidence, not Hosted verification. | Exact target identity and authoritative current catalog/history. | No current hosted query or read-only audit output. |
| 5 | Public booking policy | Static contract and disposable migration/test fixtures exist; correction is locally rehearsable. | Exact predecessor ACL/body/dependency state and ledger status. | PostgreSQL rehearsal: Docker daemon is not running. |
| 6 | Business Type | Migration and local assertions exist; static harness contract passed. | Current hosted columns, guards, and migration status. | PostgreSQL execution: Docker daemon is not running. |
| 7 | Admin | Migration and local assertions exist; static harness contract passed. | Current hosted relations, grants, policies, and migration status. | PostgreSQL execution: Docker daemon is not running. |
| 8 | Trainer MVP | Migration and local SQL/API fixtures exist; static harness contract passed. | Current hosted trainer objects, grants, RLS, and migration status. | PostgreSQL and optional HTTP/API execution: Docker daemon is not running. |
| 9 | Trainer series listing | Listing migration and static wiring exist. | Current hosted function, owner tenancy behavior, and migration status. | PostgreSQL execution: Docker daemon is not running. |

## Local checks completed

- `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .phase2-test\validate-static.ps1`: PASS.
- `npm run test:business-modules`: PASS, 2 tests.
- `npm run test:platform-admin`: PASS, 3 tests.
- `npm run test:trusted-client-ip`: PASS, 3 tests.
- `node --test lib/bookingResult.test.mjs lib/weeklyHours.test.mjs`: PASS, 4 tests.
- `npx tsc --noEmit --incremental false`: PASS.
- `npm run lint`: PASS.
- Docker Desktop local Linux engine: available and tested.
- No hosted connection was attempted.

These checks do not prove hosted schema state, migration history, Supabase Auth
behavior, PostgREST JWT role switching, hosted grants, TLS, or deployment networking.

## Local integration evidence recovered

- Docker Desktop is available as the local `desktop-linux` Linux engine.
- `.phase2-test/run-tests.ps1`: PASS, including disposable PostgreSQL Phase 2A/2B,
  RLS, Barber, Trainer, Admin, public policy, fixture, DST, deadlock, and
  independent-session concurrency coverage.
- `.phase2-test/supabase-fullstack/run.ps1`: PASS for real local Supabase Auth,
  PostgREST, owner settings, platform Admin, Barber booking/cancellation, and
  Trainer capacity/cancellation journeys. Playwright reported 4/4 PASS in 19.6s.
- Loopback wrapper tests: 3/3 PASS; published ports were tested against
  `127.0.0.1` rewrites and rejected wildcard/public/IPv6 bindings.
- Independent negative security tests: PASS for remote/Hosted URLs, credential
  and Docker-context configurations, and unsafe Compose/Docker overrides.
- Next.js lint, TypeScript, unit suites, and production build: PASS.
- The full-stack and disposable runners left no matching project containers,
  volumes, or network behind.

These results are local synthetic evidence. They do not verify the hosted target.

## Hosted-audit readiness evidence

- `validate-audit-readonly.ps1`: PASS; no mutating/side-effecting statements found.
- `read_only_schema_audit.sql`: executed locally on networkless PostgreSQL 17.6;
  `transaction_read_only=on` and migration history was absent.
- `sql_editor_schema_inventory.sql`: executed locally on networkless PostgreSQL
  17.6 and produced target and migration-fingerprint rows.
- `validate-sql-editor-evidence.ps1`: PASS on synthetic complete CSV structure;
  partial fingerprints remained Unknown and the synthetic absent ledger was blocked.
- Synthetic superuser evidence was rejected.
- Static and negative security gates pass with security-negative tests included
  in artifact scanning and no test-file exclusion.

## Remaining blockers

- Obtain an explicit hosted read-only audit approval naming project ref,
  database, operator, audit window, and evidence destination.
- Supply a dedicated PostgreSQL role or approved SQL Editor session and protected
  evidence destination. Do not grant privileges or change hosted objects.
- Reconcile exact hosted migration ledger versions only under separate approved
  narrow column/schema privileges.
- Obtain a canonical schema-only baseline or verified sanitized staging restore
  snapshot; the catalog audit is not a restorable baseline.

## Local static safety fix

`.phase2-test\validate-static.ps1` now excludes itself from its artifact URL
scan and accepts only the two explicitly approved loopback PostgreSQL targets:

- `localhost:5432/phase2b_test` with `sslmode=verify-full`
- `127.0.0.1:55422/postgres` with `sslmode=verify-full`

All non-loopback or different database targets remain rejected. The security-
negative test file is now included in static artifact scanning; no test-file
exclusion remains.

## Concrete next release gate

No hosted status can be resolved yet. The next operator-approved action is a
**Supabase SQL Editor read-only catalog audit** using
`supabase/audits/sql_editor_schema_inventory.sql` and
`supabase/audits/SQL_EDITOR_NINE_SECTION_PROCEDURE.md`, followed by
`supabase/audits/validate-sql-editor-evidence.ps1` locally.

Required authorization text:

> Authorize one read-only catalog audit of project `<project-ref>` / database
> `<database-name>` by `<operator>` during `<audit-window>`, writing unmodified
> evidence only to `<approved-output-path>`. The dedicated role may have
> catalog visibility and migration-history USAGE/column-SELECT access if separately
> approved. No role grant, privilege change, schema write, migration execution,
> migration-history repair, deployment, or hosted application-row read is authorized.
