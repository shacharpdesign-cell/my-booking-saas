# Empty Staging Schema Bootstrap Plan

Status: local preparation only. No Supabase connection, Staging write, migration,
role change, or deployment was performed. The claim that the target has no
application objects is operator-supplied and still requires live read-only
verification.

## Verified local inputs

- Intended Staging ref: `xcydfltaqgqlfwmhdssd` (not live-verified).
- Local Supabase link ref: `pgcfqexwnzbonydtyiey` (Production); never use it as
the Staging target.
- The custom-format schema archive is PostgreSQL 17.6, contains only the
  `public` and `phase2_private` application schemas, and has zero `TABLE DATA`
  entries. It excludes Auth, Storage, migration history, global roles, and
  extension definitions.
- A separate full archive has eight `TABLE DATA` entries. **Never use it for
  Staging bootstrap.**
- The schema archive was restored locally with `local-role-auth-fixture.sql`
  on networkless PostgreSQL 17.6 and the six forward migrations completed.
  The fixture has empty Auth data and a local-only `auth.uid()` implementation;
  it does not emulate Supabase Auth or Staging role membership.
- The six-migration staging package was generated and verified locally. It
  contains the exact migration prefix/hashes, excludes September history, and
  reports `deployable=false`, `schemaOnlyDdlIncluded=false` until baseline DDL
  is independently reviewed and approved.

## Materialize and inspect local DDL

Use only `production-schema.backup`, never `production-app-full.backup`. These

## Preserve Supabase-managed state


$ErrorActionPreference = 'Stop'
$pgRestore = 'C:\Users\shach\.copilot\tools\postgresql-17.6-1-windows-x64\pgsql\bin\pg_restore.exe'
$schemaArchive = 'C:\Users\shach\.copilot\schema-export\backups\production-schema.backup'
$privateDir = '<new-empty-encrypted-review-directory>'
$rawDdl = Join-Path $privateDir 'production-app-schema.raw.sql'
if (-not (Test-Path -LiteralPath $schemaArchive -PathType Leaf)) { throw 'Schema archive is missing.' }
if (Test-Path -LiteralPath $privateDir) { throw 'Use a new private directory.' }
New-Item -ItemType Directory -Path $privateDir | Out-Null
$toc = @(& $pgRestore --list $schemaArchive)
if ($LASTEXITCODE -ne 0) { throw 'Schema archive TOC check failed.' }
if (@($toc | Where-Object { $_ -like '*TABLE DATA*' -or $_ -like '*MATERIALIZED VIEW DATA*' -or $_ -like '* BLOBS *' }).Count -gt 0) {
  throw 'Archive contains data entries; stop and do not restore.'
}
if (@($toc | Where-Object { $_ -match 'SCHEMA - (auth|storage|supabase_migrations)(\s|$)' }).Count -gt 0) {
  throw 'Archive includes a managed or migration-history schema; stop.'
}
& $pgRestore --schema-only --file=$rawDdl $schemaArchive
if ($LASTEXITCODE -ne 0) { throw 'Could not materialize schema-only DDL.' }
Get-FileHash -LiteralPath $schemaArchive,$rawDdl -Algorithm SHA256
```

The raw DDL is confidential. Manually prepare and independently review a
separate sanitized copy according to `PRODUCTION-SCHEMA-ONLY-EXPORT.md`; do not
automatically strip lines with broad regular expressions. Confirm it has no
data sections, Auth/Storage/history schema creation, production credentials,
unreviewed `public` schema ACL/default-ACL changes, or unresolved owners. Do not
proceed if any owner/grantee role is missing from Staging.
Never restore or replace `auth`, `storage`, `supabase_migrations`, managed
roles, global memberships, extension definitions, production credentials, or
application data from the Production archive. Do not copy Auth users. Keep the
Staging project's existing managed Auth/Storage schemas and their ACLs intact.

The archive includes owners/object ACLs and public schema metadata. A reviewer
must sanitize a separate copy manually before Staging use:

- Remove `CREATE SCHEMA public` and `ALTER SCHEMA public OWNER` because Staging
  already owns its managed `public` schema.
- Remove Production `GRANT/REVOKE ON SCHEMA public` and Production default-ACL
  statements; do not replace Staging-managed privileges.
- The current sanitized artifact creates `phase2_private` and applies its
  reviewed schema ACL. Use it only if the preflight confirms that namespace is
  absent. If the empty namespace already exists, do not replay `CREATE SCHEMA`
  or Production schema ACL statements over it; produce and revalidate a
  separate reviewed variant that preserves Staging's existing namespace ACL.
- Review comments, defaults, SQL literals and function bodies for secrets and
  environment-specific data. Keep required application object owners and
  object-level ACLs only after verifying every role exists in Staging.
- Exclude extension DDL; verify required extensions are already installed.
  `btree_gist` is a prerequisite for Trainer. For the currently reported
  missing extension/roles, use the prepared
  [Staging prerequisite preflight](./STAGING_BOOKING_PREREQUISITE_PREFLIGHT.sql),
  [setup](./STAGING_BOOKING_PREREQUISITE_SETUP.sql), and
  [postflight](./STAGING_BOOKING_PREREQUISITE_POSTFLIGHT.sql) artifacts only
  after separate Staging approval. The setup requires an actual
  `supabase_admin` session on PostgreSQL 17.11, creates no password and does
  not create `phase2_private`; the sanitized baseline creates that schema. It
  requires the existing managed `postgres` role to have `auth` USAGE and
  `auth.uid()` EXECUTE plus REFERENCES on `auth.users`; it verifies but never
  grants those managed Auth permissions.
- Preserve transaction boundaries, RLS, triggers, constraints and object ACLs.
  Never use `--no-owner`, `--no-acl`, `--disable-triggers`, `--clean`, `CASCADE`,
  or broad regex rewriting to force a restore.

`booking_api` and `booking_executor` are custom role dependencies and are not
included as global roles by `pg_dump`. If required custom roles, their owners,
or the reviewed managed membership edge are absent or differ in Staging, stop.
Role creation, grants, password provisioning and membership changes require
separate approval. Generate a new Staging-only `booking_api` credential; never
copy Production credentials.

The SQL preflight reports database/session role and PostgreSQL capabilities but
cannot verify the Supabase project ref. Match the live target to
`xcydfltaqgqlfwmhdssd` in the trusted control plane before any setup execution.

## Local package preparation and verification

Run locally from the repository root. This only copies reviewed migrations and
operator artifacts; it makes no connection. Use a new protected output path.

```powershell
$ErrorActionPreference = 'Stop'
$inventory = 'C:\Users\shach\Downloads\booking_hosted_schema_inventory_app_scope.txt'
$through = '20261030140000'
$package = '<new-protected-output-directory>'
if (Test-Path -LiteralPath $package) { throw 'Choose a new empty package path.' }
powershell.exe -NoProfile -File .\supabase\audits\prepare-staging-release.ps1 `
  -InventoryPath $inventory -OutputPath $package -ThroughVersion $through
if ($LASTEXITCODE -ne 0) { throw 'Staging package preparation failed.' }
powershell.exe -NoProfile -File (Join-Path $package 'operator\verify-staging-package.ps1') `
  -PackagePath $package `
  -SupabaseCliPath 'C:\Users\shach\.copilot\tools\supabase-cli-3.1.0-windows-amd64\supabase.exe'
if ($LASTEXITCODE -ne 0) { throw 'Package integrity verification failed.' }
Get-ChildItem (Join-Path $package 'supabase\migrations') -File |
  Sort-Object Name | Get-FileHash -Algorithm SHA256
```

A successful package verifier is **not deployment approval**: the manifest
should still say `deployable=false` until the reviewed sanitized schema-only
baseline and dependency/role manifest have their own acceptance.

## Staging target preflight

Before any restore or migration, the owner/operator must:

1. Verify project name, ref `xcydfltaqgqlfwmhdssd`, database, region and
   environment in the Supabase control plane; verify Production is a different
   ref. Do not trust the local Supabase link.
2. Obtain explicit written approval naming operator, window, change approver,
   evidence destination, restore point, and the specific Staging write scope.
3. Obtain a current Staging provider backup/PITR restore point and prove a
   restore into a separate isolated project/database before the bootstrap.
4. Run `SQL_EDITOR_IDENTITY_PREFLIGHT.sql` and the target inventory read-only.
   Verify exact database/role/server version; no superuser assumption is
   permitted as proof of limited-role access. Confirm there are no unexpected
  application relations, views, sequences, or functions, and record whether
  the `phase2_private` namespace itself is absent or present/empty. Check the
  target migration ledger state.
5. Verify Staging has its managed Auth and Storage objects, required roles,
   exact `booking_executor` membership state, and `btree_gist`. The archive
   does not provide or prove any of these target-global objects.
6. Keep application maintenance mode enabled and the pilot write gate closed.
   If `pilot_control` has no row, treat writes as closed; do not invent or enable
   a row until synthetic Staging test writes are separately approved.

## Baseline restore command shape

Only after the sanitized SQL and role/dependency manifest are independently
reviewed, and Staging restore is separately authorized, use a protected libpq
service configured by the approved secret manager. Do not print the service
file, connection parameters, command output containing secrets, or dump text.
The service must use the exact verified Staging direct endpoint, database, CA,
`sslmode=verify-full`, and a Staging application name. It must not reuse the
Production connection service.

```powershell
$ErrorActionPreference = 'Stop'
$stageService = 'staging-schema-bootstrap-approved'
$sanitized = '<reviewed-sanitized-schema-only.sql>'
$env:PGSERVICEFILE = '<protected-staging-service-file>'
$env:PGPASSFILE = '<protected-staging-pgpass-file>'

# First run a read-only identity query and compare its database, role, and
# server version to the independently verified Staging target record.
psql -X --no-password -d "service=$stageService" -v ON_ERROR_STOP=1 `
  -c "SELECT current_database(), current_user, session_user, current_setting('server_version'), current_setting('application_name')"
if ($LASTEXITCODE -ne 0) { throw 'Staging identity preflight failed; stop.' }

# Restore only the reviewed, sanitized DDL, atomically. No data or managed schemas.
psql -X --no-password -d "service=$stageService" -1 -v ON_ERROR_STOP=1 -f $sanitized
if ($LASTEXITCODE -ne 0) { throw 'Baseline restore failed and should have rolled back; stop and inspect.' }
```

`current_database()`/role/version alone cannot prove a project ref. Match the
protected service target to the approved Dashboard project ref before the query;
verify the target in the Supabase control plane. If the sanitized DDL contains
unexpected `auth`, `storage`, `supabase_migrations`, `CREATE ROLE`, `COPY`,
`INSERT`, or data sections, do not restore it.

## Six migration stages and gates

Use the verified CLI `3.1.0`, generated package workdir, and explicit
`--remote=xcydfltaqgqlfwmhdssd`; never use a bare `--remote` or repository-root
workdir. Each cumulative stage requires separate approval. `db push --dry-run`
must show the exact Staging target and exactly the next pending version before
that one version is applied. Stop on any unexpected pending version or target.

| Order | Version | Required preflight/postflight focus |
|---:|---|---|
| 1 | `20261029110000` | Exact 9-column catalog predecessor, source policy column/check, observed RPC ACL, role/membership state, no dependent objects; postflight 10-column signature and least-privilege EXECUTE ACL. |
| 2 | `20261029120000` | Phase 2B functions/RLS and Phase 2A constraints; absent Business Type column/guard; verify owner-only type behavior. |
| 3 | `20261029130000` | Managed `auth.uid()` returns uuid; no executor `auth` USAGE; helper absent; exact booking role flags; postflight postgres-owned SECURITY DEFINER, `search_path=pg_catalog`, executor-only EXECUTE. |
| 4 | `20261029160000` | Business Type, corrected catalog, `public_available_slots`, Auth wrapper and restricted profile writes; Admin objects absent; postflight RLS/grants/Admin RPC restrictions. |
| 5 | `20261030110000` | Customers/Phase 2B lock and write-gate helpers, Business Type/Admin guards, `btree_gist`, exact roles; Trainer objects absent; postflight RLS, capacity triggers, exclusion constraint and grants. |
| 6 | `20261030140000` | Trainer tables and Auth wrapper present; listing function absent; postflight owner-scoped function signature, owner/security/search path and EXECUTE ACL. |

## Managed-Role ACL Execution

Migration `20261029110000` applies the function ACL `REVOKE`/`GRANT` statements
under `SET LOCAL ROLE booking_executor`, the function owner, after revoking the
temporary schema CREATE grant as `postgres`. It then returns to `postgres`
before removing the temporary executor membership. This preserves the
`SECURITY DEFINER` owner and exact `booking_executor` EXECUTE grantor without
changing the verified managed membership or adding a role edge. The candidate
was rehearsed successfully on PostgreSQL 17.11 with the exact sanitized
baseline and non-superuser managed-role fixtures. The prerequisite setup,
baseline restore, and all six migrations passed in order. The local Auth fixture
modeled pre-existing `postgres` USAGE on `auth`, EXECUTE on `auth.uid()`, and
REFERENCES on `auth.users`; the read-only gates verify these permissions and
the setup never grants them. Final ACL checks confirmed the catalog RPC grants
EXECUTE only to anon, authenticated and booking_executor; the Auth wrapper is
postgres-owned, with postgres and booking_executor ACL entries only. API,
service_role, authenticator and all other tested unauthorized roles were
denied. Auth and pilot-control fixtures remained empty. This updates the
pending migration source and hash pin only; it does not edit or fabricate
Production migration history. Hosted Staging identity and managed ACLs remain
to be verified before any separately approved deployment.

After each migration, verify only its exact migration-history version and
migration-specific catalog state. Stop at first failure. All migrations are
transactional; do not repair history, continue to later versions, use CASCADE,
or rewrite an applied file. Preserve earlier committed stages. Recover by
reviewing the failed preflight and using an isolated restore/PITR target; no
in-place Staging reset is authorized by this plan.

## Real Staging Auth and tenant checks

Only after the migration chain is approved and deployed, use confirmed,
Staging-only Auth accounts/JWTs from a secret manager. Do not create accounts
or seed fixtures without a separate Staging-write approval. Never use Production
users, JWTs, `service_role`, or credentials.

Read-only checks with two distinct confirmed owners and one authorized staging
admin:

- `/auth/v1/user`: each JWT resolves to its expected Staging user ID and is confirmed.
- PostgREST `profiles`: each owner sees exactly their own profile; the other
  tenant profile returns no rows; anonymous profile read is denied/empty.
- `POST /rest/v1/rpc/platform_admin_check`: true only for the authorized admin;
  false for each owner. `platform_admin_list_businesses` is denied to owners.
- `trainer_owner_list_sessions` and `trainer_owner_list_series`: each owner
  receives only their own rows. `trainer_owner_list_registrations` with the
  other tenant's session ID returns authorization denial/unavailable behavior.
- Keep response bodies and logs free of names, phone numbers, JWTs and tokens;
  record status/count/boolean outcomes only.

Because this target is described as empty, meaningful cross-tenant Trainer
checks require existing approved staging fixtures. Creating synthetic accounts,
admin grants, trainer sessions, or enabling pilot writes are Staging data writes
and need explicit separate approval. The existing read-only operator script
covers Auth confirmation, profile RLS, admin decisions and unauthenticated admin
routes; it does not itself provision those fixtures.

## Recovery requirements

- Keep the pre-bootstrap Staging backup/PITR restore point and its restore-test
  evidence outside the repository.
- Baseline restore is a single transaction. If it fails, stop and inspect the
  rollback; do not reset the project or retry with ownership/ACL/triggers disabled.
- Each migration is separately transactional. If one fails, verify no history
  row and no partial DDL, then investigate. Never roll back by deleting history
  rows or dropping objects with CASCADE.
- If recovery is required, restore PITR/backup into a separate isolated target;
  never restore Production over Staging or reset the existing Staging project.

## Current decision

**Preparation: PASS locally. Staging bootstrap/deployment: NO-GO.** The local
six-migration package and the schema-only archive/local Auth fixture have been
validated, but Staging project identity, empty schema state, custom-role and
membership state, Auth/Storage/extension availability, backup/PITR, and
owner-approved sanitized baseline restore remain unverified. The generated
migration package also intentionally remains `deployable=false` and contains no
schema DDL.
