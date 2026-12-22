# Hosted read-only nine-section audit runbook

This runbook prepares an audit; it does not authorize a hosted connection.
Never execute it until the exact project, database, operator, window, and evidence
destination have been approved.

## Authorization gate

Stop if any of these are absent:

- Project ref and database identity verified from the trusted control plane.
- Dedicated non-superuser, non-`BYPASSRLS` login role.
- Approved TLS root certificate and direct database endpoint.
- Approved evidence destination.
- Operator and audit-window approval.

No role creation, grant, migration, schema write, application-row read, or
migration-history repair is authorized by this runbook.

## Minimum role checks

Before the audit, the operator must confirm that the role:

- Has `CONNECT` only as needed for the audit.
- Is non-superuser and non-`BYPASSRLS`.
- Has no effective table-write or schema-create privilege in audited schemas.
- Has catalog visibility for target metadata.

Optional migration ledger access requires separate approval and only:

- `USAGE` on `supabase_migrations`.
- `SELECT(version)` on `supabase_migrations.schema_migrations`.

Do not grant table-wide migration-history SELECT.

## Protected PowerShell setup

Unset connection overrides, point libpq at protected service and pgpass files,
and preserve the read-only target identifier. Never place secrets in arguments,
`.env`, shell history, or evidence.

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
```

Run the existing audit transaction:

```powershell
psql -X --csv -v ON_ERROR_STOP=1 `
  -d 'service=<approved-service-name>' `
  -f 'supabase\audits\read_only_schema_audit.sql' `
  -o $evidence
if ($LASTEXITCODE -ne 0) { throw 'Schema audit failed; preserve output and stop.' }
```

## Required evidence checks

1. Inspect only the first `target` result before interpreting later rows:

```powershell
Get-Content $evidence -TotalCount 2
```

2. Confirm the database name, executing role, application name, PostgreSQL
   version, and `transaction_read_only=on` match the approval.
3. Stop and quarantine evidence if target identity or read-only state differs.
4. Confirm `migration_history_access=READABLE` before using version rows.
5. Preserve the unmodified CSV, target identifier, timestamp, operator, script
   hash, approval reference, and evidence hash.

## Nine-section interpretation

The audit fingerprints these nine areas: Phase 2A foundation, Phase 2B booking,
Barber booking, Customer information, Public booking policy, Business Type,
Admin, Trainer MVP, and Trainer series listing.

Use only these labels:

- `Applied` means every marker in the fingerprint is present; it is not migration history.
- `Absent` means no marker in the fingerprint was observed.
- `Unknown` means the fingerprint is partial or catalog visibility is incomplete.
- `Hosted Unknown` means no approved target output exists, regardless of local tests.

Do not infer migration status from an object name or local synthetic result.
Reconcile exact ledger versions, if readable, with deployment records and a
semantic schema comparison.
