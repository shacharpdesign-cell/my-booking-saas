# Supabase SQL Editor nine-section procedure

This procedure authorizes no hosted action. Do not run it until the Supabase
project, database, operator, audit window, and evidence destination are named
in a separate approval.

## Before opening SQL Editor

1. Production project confirmation and written approval are prerequisites.
   From the trusted control plane, record project ref, project name, region,
   database name, operator, audit window, and evidence destination. SQL Editor
   text alone is not project identity proof.
2. Execute `SQL_EDITOR_IDENTITY_PREFLIGHT.sql` first. Export its three result
   sets or preserve one complete result export. It reports `current_role`,
   session role, superuser/BYPASSRLS flags, and effective catalog/write capabilities.
3. A privileged SQL Editor role may execute the inventory, but its catalog
   evidence is valid only for the visibility granted to that role. It is not
   evidence that a dedicated least-privilege role has matching visibility or no
   write privileges. A privileged result must be labeled
   `PRIVILEGED_CATALOG_EXECUTION`; `least_privilege_permissions_proven=false`.
4. Prefer or separately approve a dedicated non-superuser, non-BYPASSRLS role
   for least-privilege evidence collection. No role may be created or granted
   as part of this procedure.
5. Do not add temporary grants, disable RLS, create objects, change settings,
   execute RPCs, or read application-table or migration-history rows.

## Run

After confirming the preflight, open `sql_editor_schema_inventory.sql` in
Supabase SQL Editor and execute the whole file once. If SQL Editor presents a result set rather than one file
execution, verify that the final result is the `section/object_name/`
`evidence_state/details` inventory and that no DDL or mutation appears in SQL.

The file inventories these nine feature areas:

1. Phase 2A foundation
2. Phase 2B booking
3. Barber booking
4. Customer information
5. Public booking policy
6. Business Type
7. Admin
8. Trainer MVP
9. Trainer series listing

## Output validation before download

Verify the first relevant `target` row has:

- `database` matching the approved database name
- `current_role` matching the reviewed SQL Editor identity
- `session_role` matching the session identity expected by the approval
- `server_version` corresponding to PostgreSQL 16 or newer
- `current_user_is_superuser` recorded exactly as observed
- `bypasses_rls` recorded exactly as observed
- `execution_role_class` explicitly privileged or non-superuser

Stop and quarantine if database identity differs or the target row is missing.
Do not reject valid catalog evidence solely because it ran as a privileged role;
record the privilege limitation and keep least-privilege proof separately. A missing target row or partial
result set means `Unknown`, not pass.

Before interpreting migration entries, verify:

- `migration_history` is only a relation/version-column catalog result.
- It does not contain migration names or statements.
- Exact ledger rows are not obtained from this inventory.
- `migration_fingerprint=ALL_FINGERPRINT_MARKERS_PRESENT` is only a schema
  fingerprint; it does not establish deployment history or object semantics.
- `PARTIAL_FINGERPRINT` and `NO_FINGERPRINT_MARKERS_PRESENT` remain Unknown/Absent
  as defined by the evidence; no migration is promoted to applied.

## Export

Export the complete result set as CSV to the approved access-controlled evidence
folder. Do not include screenshots, passwords, JWTs, API keys, or application
row extracts. Preserve:

- Project ref and database name from the control plane
- Approval reference
- Audit operator and UTC timestamp
- Script SHA-256 hash
- Raw CSV SHA-256 hash
- SQL Editor role/session identity
- Redaction reviewer and redacted CSV location

Calculate the script hash locally:

```powershell
Get-FileHash '.\supabase\audits\sql_editor_schema_inventory.sql' -Algorithm SHA256
Get-FileHash '<approved-output-path>' -Algorithm SHA256
```

## Sensitive metadata and redaction

The raw inventory can contain:

- Database, schema, relation, role, owner, and ACL names
- Function signatures and SQL definitions
- Trigger, policy, constraint, index, and view definitions
- Supabase-managed and application schema metadata
- Comments or configuration strings that may contain secrets

Keep the raw export private. Create a second, reviewer-signed redacted copy.
Redact JWT/API/key values, passwords, DSNs, private key material, and personal
identifiers. Do not strip or summarize fingerprints, migration marker names,
ACL boundaries, owner names needed for migration review, or target identity.
Review function definitions individually before sharing them.

## Automated local validation

After export and before migration rehearsal:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File .\supabase\audits\validate-sql-editor-evidence.ps1 `
  -EvidenceCsv '<approved-output-path>' `
  -ExpectedDatabase '<approved-database-name>' `
  -ExpectedProjectRef '<approved-project-ref>' `
  -ApprovalReference '<approval-reference>'
```

The validator rejects missing target/fingerprint/nine-section/required-section
evidence, malformed JSON, duplicate feature rows, contradictory states, or
missing identity fields. Privileged execution produces an explicit warning and
remains catalog-valid; it is not proof of limited-role permissions. It reports
partial and absent fingerprints without promoting them to deployment status.
