# Supabase read-only schema audit

`read_only_schema_audit.sql` is a PostgreSQL catalog audit for a separately
authorized, read-only hosted inspection. It does not read business, customer,
appointment, Auth, or migration-name/statement rows. If the migration ledger is
readable, it selects only `supabase_migrations.schema_migrations.version`.

For the Supabase SQL Editor, use
[sql_editor_schema_inventory.sql](./sql_editor_schema_inventory.sql). It is a
single plain `WITH ... SELECT` statement (no psql directives or transaction
settings) and inventories catalog metadata for columns, constraints, indexes,
RLS, functions, triggers, grants, roles, memberships, types, sequences, and
extensions. It never selects application-table rows. It reports migration
history relation/column presence but intentionally does not read history rows;
if a history table is present, collect only its `version` column separately
after confirming the target and approved read-only access. Review function
definitions for embedded secrets before sharing any output.

For the supplied pilot object-presence findings, migration dependency order,
baseline gates, rehearsal evidence requirements, and recovery checklist, see
[PILOT-DATABASE-RELEASE.md](./PILOT-DATABASE-RELEASE.md). That packet does not
authorize hosted access, migration-history repair, or migration execution.

For the forward-only CLI workdir, schema-state evidence manifest, pinned
migration hashes, approval gates, and operator commands, see
[PILOT-SCHEMA-BASELINE-RELEASE.md](./PILOT-SCHEMA-BASELINE-RELEASE.md). The
package builder
[prepare-forward-release.ps1](./prepare-forward-release.ps1) includes only the
six reviewed forward migrations and rejects changed inventory or migration
hashes. It deliberately omits the September historical files; it does not
create historical migration rows or establish a hosted connection.

For the staging-ref-specific bootstrap readiness, schema-only source
requirements, migration dependency matrix, and staging-only preflight/CLI/
postflight/recovery procedure, see
[PILOT-STAGING-BOOTSTRAP.md](./PILOT-STAGING-BOOTSTRAP.md). Generate a
staging-target-recording migration package with
[prepare-staging-release.ps1](./prepare-staging-release.ps1); package
preparation is local-only and does not connect to the target. Its target
manifest is evidence only; the CLI still requires an explicit staging `--remote`
target and target-output verification.

For the empty-Staging application-schema restore plan, protected-object
preservation rules, exact six-stage preflight/postflight sequence, Auth tenant
checks, and backup/recovery gates, see
[STAGING_EMPTY_SCHEMA_BOOTSTRAP_PLAN.md](./STAGING_EMPTY_SCHEMA_BOOTSTRAP_PLAN.md).
It is a local preparation document; the package remains non-deployable until a
reviewed sanitized baseline and its separate Staging approvals exist.

The production-to-staging schema-only export procedure is documented in
[PRODUCTION-SCHEMA-ONLY-EXPORT.md](./PRODUCTION-SCHEMA-ONLY-EXPORT.md). It
preserves reviewed application ownership and ACL evidence while excluding
application data, extension objects, global role exports, and Supabase-managed
Auth/Storage schemas. The document is preparation only; it authorizes no
Production connection, export, restore, or Staging write.
Its focused [schema export privilege preflight](./schema_export_privilege_preflight.sql)
reads metadata only and must be reviewed together with indirect privileges;
it is not a complete authorization proof.
The stricter [one-command export](./export-production-schema.ps1) uses
[schema_export_gate.sql](./schema_export_gate.sql) and refuses to proceed
unless its local configuration, encryption, target, and conservative
privilege checks pass. It does not automate secret sanitization or approve
restores.

The pinned Supabase CLI's schema-only command and its verified privilege,
credential-output, and hosted-side-effect limitations are documented in
[SUPABASE-CLI-SCHEMA-EXPORT.md](./SUPABASE-CLI-SCHEMA-EXPORT.md). Do not use
that CLI for Production export under the dedicated-read-only/no-role-change
boundary.

The Public Booking Policy correction is a separate forward migration:
[20261029110000_public_booking_policy_catalog_correction.sql](../migrations/20261029110000_public_booking_policy_catalog_correction.sql).
It leaves the historical `20260930220000` file unchanged, checks the exact
hosted predecessor/ACL shape, removes PUBLIC/service-role execution, and fails
transactionally if a dependent object prevents replacing the catalog RPC.
Its SQL and dependent-view rollback cases run in the disposable harness.

If the existing hosted inventory export lacks only the Public Booking Policy
predecessor details, use
[public_booking_policy_reconciliation.sql](./public_booking_policy_reconciliation.sql)
instead of rerunning the broad inventory. It is a single SELECT-only statement
for the catalog RPC, cancellation source column, dependencies, RLS/grants, and
relevant role metadata; it reads no application or migration-history rows.

The feature matrix is a presence fingerprint, not a semantic comparison or
migration-history assertion. The legacy labels `Applied`, `Absent`, and
`Unknown` describe only whether its expected markers are fully present,
missing, or partial; they do not establish migration status. Inspect the
catalog definitions, grants, and exact migration versions together before
classifying a hosted migration. Never infer a production status from local
synthetic tests or from either inventory's marker summary.

## Local validation

The script was exercised in PostgreSQL 17.6 in a disposable Docker container
with no network, published ports, or persistent volume. Synthetic databases
verified all 186 markers across nine complete feature fingerprints, plus absent
and partial fingerprints; present, absent, and unreadable migration history;
and restricted migration-version privileges. A non-superuser,
non-`BYPASSRLS`, no-write login completed the audit. Permanent and temporary
table-creation attempts in read-only transactions were rejected. No hosted
database was contacted.

The audit queries `pg_auth_members.inherit_option`, `set_option`, and `grantor`,
so the server must be PostgreSQL 16 or newer. It uses psql conditional commands;
use psql 16 or newer and `-X -v ON_ERROR_STOP=1`.

The SQL Editor inventory was separately validated on PostgreSQL 17.6 with
empty, complete, and partial synthetic schemas. A supplied-marker-shaped
fixture produced Customer Information 8/8, Public Booking Policy 3/5, no
Business Type/Admin/Trainer markers, and absent migration history. It runs in a
read-only transaction and does not return migration-history row values.

## Required access

Use a dedicated login role for the audit, not `postgres`, `service_role`, or a
project owner. It must have `CONNECT`, be non-superuser, non-`BYPASSRLS`, and
have no effective schema-create or table-write privileges in the audited
schemas. The output includes the role flags and effective create/write checks.
Catalog visibility is needed for schema,
role, RLS-policy, constraint, function, trigger, and grant metadata. The script
starts a `READ ONLY` transaction and reports the database, login, application
name, server version, and transaction read-only state.

To include exact ledger versions, the role additionally needs `USAGE` on
`supabase_migrations` and column-level `SELECT(version)` on
`supabase_migrations.schema_migrations`. The script does not change grants and
gracefully reports missing history or permissions. Do not grant table-wide
SELECT solely for this audit. If the narrow permissions are not already
available, request separate authorization for a metadata-only grant; otherwise
the migration-version result remains unavailable.

The pgpass entry format is `<host>:<port>:<database>:<user>:<password>`.
Restrict the file ACL to the audit operator and escape colons or backslashes in
values as required by libpq. Do not share the password file or include it with
the evidence bundle.

## Separately authorized hosted procedure

1. Obtain explicit approval naming the Supabase project, audit window, operator,
   and approved evidence destination. Confirm the target database is PostgreSQL
   16 or newer. This procedure is not authorization to create a role, grant
   privileges, repair history, apply migrations, or modify schema.
2. Obtain the host, port, database name, read-only audit login, and TLS root
   certificate from the trusted project control plane. Configure a dedicated
   psql service entry outside the repository, for example:

   ```ini
   [supabase-schema-audit-ro]
   host=<approved-direct-db-host>
   port=<approved-port>
   dbname=<approved-db-name>
   user=<read-only-audit-role>
   sslmode=verify-full
   sslrootcert=<approved-root-certificate-path>
   application_name=schema-audit-<project-ref>-<audit-id>
   ```

   Store the password in a dedicated pgpass file outside the repository and
   restrict its Windows ACL to the audit operator. Do not put credentials in
   shell history, command arguments, `.env` files, or collected evidence. Prefer
   the direct TLS database endpoint; use a pooler only if its role and TLS
   behavior have been verified for this read-only connection.
3. In PowerShell, point libpq at those protected files and clear connection
   overrides that could redirect the audit. Set `$evidence` to the approved,
   access-controlled output path:

   ```powershell
   $ErrorActionPreference = 'Stop'
   'PGHOST','PGHOSTADDR','PGPORT','PGDATABASE','PGUSER','PGPASSWORD','PGOPTIONS',
   'PGSERVICE','PGSSLMODE','PGSSLROOTCERT','PGSSLCERT','PGSSLKEY','PGSSLCRL',
   'PGSSLCRLDIR','PGAPPNAME','PGTARGETSESSIONATTRS' |
     ForEach-Object { Remove-Item "Env:$_" -ErrorAction SilentlyContinue }
   $env:PGSERVICEFILE = '<protected-service-file-path>'
   $env:PGPASSFILE = '<protected-pgpass-file-path>'
   $evidence = '<approved-output-path>\schema-audit-<unique-audit-id>.csv'
   if (Test-Path $evidence) { throw 'Evidence file already exists; choose a new path.' }

   psql -X --csv -v ON_ERROR_STOP=1 `
     -d 'service=supabase-schema-audit-ro' `
     -f 'supabase\audits\read_only_schema_audit.sql' `
     -o $evidence
   if ($LASTEXITCODE -ne 0) { throw 'Schema audit failed; preserve output and stop.' }
   ```

4. Inspect the first `target` result before interpreting any other evidence.
   For example, review `Get-Content $evidence -TotalCount 2`.
   Verify the expected database, audit role, application name/project reference,
   PostgreSQL version, and `transaction_read_only=on`. Stop and quarantine the
   output if any target field is unexpected. Confirm
   `migration_history_access=READABLE` before using the version list; otherwise
   treat migration history as unknown.
5. Preserve the unmodified output, service-file target identifier (not its
   password), audit timestamp/operator, script revision/hash, and approval
   reference in the approved evidence store. Calculate the script hash with:

   ```powershell
   Get-FileHash 'supabase\audits\read_only_schema_audit.sql' -Algorithm SHA256
   ```

   Review migration versions against deployed change records and schema
   fingerprints. If metadata visibility is incomplete or any marker is partial,
   classify the affected feature as `Unknown`; do not run `supabase db push` or
   replay a proposal to resolve it.

## Reconciliation evidence matrix

This is the pre-audit evidence available from this repository. “Unknown” means
the current hosted state was not queried; documentation statements are recorded
as claims, not promoted to current verification.

| Migration / scope | Repository evidence | Hosted status before approved audit |
|---|---|---|
| Phase 2A foundation | Design/proposal is explicitly a local review artifact; docs say production objects were separately verified. | Unknown; do not apply the proposal. |
| Phase 2B booking foundation | Proposal is explicitly not a deployment source; docs say production roles, RPCs, and constraints were separately verified. | Unknown; do not apply the proposal. |
| `20260930193000` customer information | Migration file exists; deployment doc states it was applied on 2026-09-30 and says history was not baselined. | Unknown in this audit; documentation reports Applied. Never replay it without reconciliation. |
| `20260930220000` public booking policy | Migration file exists; no production deployment status is documented. | Unknown. |
| `20261029120000` Business Type | Additive migration and staging/release sequence exist in the repository. | Unknown; stage/review before any separately authorized deployment. |
| `20261029160000` Admin | Additive migration and initial-admin operator procedure exist in the repository. | Unknown; stage/review and authorize separately. |
| `20261030110000` Trainer MVP | Migration and local tests exist; docs call them local artifacts and require separate review/authorization before Production. | Unknown; no production deployment evidence. |
| `20261030140000` Trainer series listing | Migration file exists and depends on Trainer MVP objects. | Unknown; no production deployment evidence. |

The authorized audit supplies exact version rows only if the ledger exists and is
readable. It cannot prove who deployed a version, whether deployed SQL matches
the checked-in migration, or whether the current schema is semantically correct;
compare its output with reviewed deployment records and approved staging
rehearsal before any baseline or release decision.
