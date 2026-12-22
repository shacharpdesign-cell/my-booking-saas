# Staging PostgreSQL 17.11 Postgres-Only Release Runbook

This runbook is self-contained for the reviewed Staging package. It performs no Hosted operation until every read-only and approval gate passes. Do not run it against Production.

## Frozen artifact hashes

- Original sanitized baseline: `76CA2C865BD986F3055CEECC6C4E044F961272DC1F90C4D18AD17CBDB3AB2097`
- Transformed baseline: `2F7D12C61B827742FC6058E3F02B17DB7B96D02D77AF30AF1D38430911E7B0D7`
- Restore wrapper: `E484CB84359E787B432E479FDAC7A5FEA94FD9BCCA50BDB08B5EE655DB419873`
- Setup: `22E950859F4F3CD17577D258E326CF524162847479C64AAD5CF3F65109ECBEB8`

The six migration hashes are frozen in `validate-production-baseline-preparation.ps1` and `release-manifest.json`.

## 1. Identity and approval

Use only project ref `xcydfltaqgqlfwmhdssd`. Verify it in the trusted Supabase control plane. Record project name, database, region, PostgreSQL 17.11, operator, approver, change window, and evidence destination.

Stop if:

- the control plane ref differs;
- the target is Production;
- the target database or region differs;
- no written change approval exists;
- the local CLI link is used instead of `--remote`.

## 2. Read-only preflight

Execute in read-only SQL Editor mode:

```sql
\i supabase/audits/SQL_EDITOR_IDENTITY_PREFLIGHT.sql
\i supabase/audits/STAGING_BOOKING_PREREQUISITE_PREFLIGHT.sql
```

Stop if PostgreSQL is not 17.11, `postgres` is superuser/BYPASSRLS, `postgres` is not CREATEROLE, `public` owner differs, Auth/Storage is missing, or role/membership metadata is unexpected.

Do not run setup merely to reconcile drift. Missing `booking_api`, `booking_executor`, or `btree_gist` are valid setup inputs.

## 3. Free-plan backup and isolated restore

Free-plan Staging does not have paid PITR. Use three logical evidence sets:

1. Schema dump: application schemas and database objects, excluding Auth, Storage, migration history, and unrelated managed schemas.
2. Data dump: application-table data only, after confirming it contains no real customer/appointment/customer-token rows.
3. Role dump: custom role names/options/memberships, excluding passwords and secrets.

Operator examples, after verifying the pinned CLI and exact ref:

```powershell
$dumpDir = 'C:\secure-release\staging-backup'
New-Item -ItemType Directory -Force -Path $dumpDir | Out-Null

supabase db dump --workdir C:\secure-release\staging-dump-workdir `
  --remote=xcydfltaqgqlfwmhdssd `
  --schema public,phase2_private `
  --file "$dumpDir\staging-schema.sql"

supabase db dump --workdir C:\secure-release\staging-dump-workdir `
  --remote=xcydfltaqgqlfwmhdssd `
  --data-only `
  --schema public,phase2_private `
  --file "$dumpDir\staging-data.sql"

supabase db dump --workdir C:\secure-release\staging-dump-workdir `
  --remote=xcydfltaqgqlfwmhdssd `
  --role-only `
  --file "$dumpDir\staging-roles.sql"
```

Review dump text before transport. Dump output must contain no credentials, secrets, real customer data, Auth data, Storage object data, or migration-history rows.

Hash each dump and restore them into a different disposable project/database. Verify schema, custom role flags/memberships, RLS, ACLs, trigger dependencies, extension placement, migration ledger, and exact row counts without exposing row contents.

Stop if the dump or restore contains credentials, real customer data, unexpected schemas, unexpected roles, or migration-history repair statements.

## 4. Setup

Execute [STAGING_BOOKING_PREREQUISITE_SETUP_POSTGRES_HOSTED.sql](STAGING_BOOKING_PREREQUISITE_SETUP_POSTGRES_HOSTED.sql) in a transaction as the verified `postgres` login.

Expected outcomes:

- missing booking roles are created;
- `btree_gist` is created in `extensions` if absent;
- role memberships are exactly two automatic memberships granted by `supabase_admin`;
- no extra grantor, inherit, or set edge exists;
- `public` remains owned through `pg_database_owner` and effective owner `postgres`.

## 5. Baseline restore

Verify both baseline hashes. Generate the transformed baseline only with:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File .\prepare-postgres-only-sanitized-restore.ps1 `
  -SourceBaseline C:\secure-release\staging-app-schema.sanitized.sql `
  -OutputBaseline C:\secure-release\STAGING_POSTGRES_ONLY_SANITIZED_BASELINE.sql
```

Invoke the wrapper only with psql:

```powershell
psql -X --no-password `
  -d "service=staging-restore-approved" `
  -1 -v ON_ERROR_STOP=1 `
  -v baseline=C:\secure-release\STAGING_POSTGRES_ONLY_SANITIZED_BASELINE.sql `
  -f .\STAGING_POSTGRES_ONLY_SANITIZED_RESTORE.sql
```

Stop on any SQL warning/error, owner mismatch, ACL mismatch, RLS mismatch, trigger/dependency mismatch, or temporary privilege remaining.

## 6. Migration ledger and package

Do not repair history. Do not use `--include-all`. The first push creates the CLI history table only by executing its local migration files.

Verify the package and pinned CLI binary:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File .\verify-staging-package.ps1 `
  -PackagePath C:\secure-release\staging-package `
  -SupabaseCliPath C:\tools\supabase-cli-3.1.0-windows-amd64\supabase.exe
```

The CLI must report `3.1.0`. The package checker must pass exact ref, prefix, hashes, no historical migrations, no link state, and no synthetic fixtures.

Validate CLI syntax before execution:

```powershell
supabase db push --help
supabase db dump --help
```

Only use `--workdir` and explicit `--remote=xcydfltaqgqlfwmhdssd`. Never use a repository root, bare `--remote`, or a local link.

## 7. Staged migration order

For each cumulative package:

1. Rebuild the exact prefix for only the next version.
2. Run `db push --dry-run --workdir <package> --remote=xcydfltaqgqlfwmhdssd`.
3. Confirm `Target:` is the Staging ref and exactly one pending migration is listed.
4. Obtain stage-specific approval.
5. Apply only that version.
6. Run postflight and migration-specific assertions.
7. Advance only after acceptance.

Order:

1. `20261029110000_public_booking_policy_catalog_correction.sql`
2. `20261029120000_business_type.sql`
3. `20261029130000_current_auth_uid_wrapper.sql`
4. `20261029160000_platform_admin_mvp.sql`
5. `20261030110000_trainer_sessions_mvp.sql`
6. `20261030140000_trainer_series_listing.sql`

## 8. Postflight

After setup and baseline, run `STAGING_BOOKING_PREREQUISITE_POSTFLIGHT.sql` read-only.

After each migration, verify:

- exact migration-history version present and no extra version;
- object signature, owner, SECURITY DEFINER, fixed search path;
- direct/effective EXECUTE ACL;
- RLS and policy roles/expressions;
- constraint/index/trigger/dependency state;
- temporary role and schema privileges absent;
- no booking role privilege drift.

## 9. Failure recovery

On any SQL or migration failure:

- stop immediately;
- preserve only sanitized logs and evidence;
- verify the failed transaction rolled back and no history row exists;
- do not delete history rows or repair them;
- do not replay earlier migrations;
- retain already committed earlier stages;
- after owner-approved correction, rebuild a forward package and rerun only the missing stage.
