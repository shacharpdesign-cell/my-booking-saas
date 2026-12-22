# Final Production metadata operator procedure

This is catalog evidence collection only. It does not authorize a schema dump,
Staging restore, migration, role change, privilege change, deployment, or data read.

## Operator approval prerequisites

Obtain written approval naming:

- Exact Production project ref and database name.
- Region and trusted direct database endpoint.
- Operator and audit window.
- Approved evidence destination.
- PostgreSQL major/minor observed from the target.
- Whether a separate dedicated least-privilege identity is available.

Do not infer identity from a local link, public URL, inventory, or display name.

## SQL Editor execution

1. Execute `SQL_EDITOR_IDENTITY_PREFLIGHT.sql` first.
2. Record target, role, superuser, BYPASSRLS, schema-create, TEMP, and table-write capabilities.
3. If the executing role is privileged, label the evidence
   `PRIVILEGED_CATALOG_EXECUTION`; it does not prove least-privilege behavior.
4. Execute `FINAL_PRODUCTION_METADATA_COLLECTION.sql` once.
5. Export the complete result set as CSV. Do not export application rows.

The final collector returns only:

- Target identity and server version.
- Selected role flags and booking role memberships.
- Required relation/constraint/trigger/function presence and validation state.
- Public Booking catalog signature, owner, security/configuration, effective execute,
and dependency count.
- Cancellation source-column and executor SELECT capability.
- `btree_gist`/other scoped extension metadata.
- Migration-history relation/version-column presence only.

It does not output function definitions. It does not read migration-history rows,
customer rows, appointment rows, Auth/Storage data, or application-table values.

## Sensitive metadata review

Review the exported CSV before sharing. Potentially sensitive fields include:

- Database, role, schema, owner and object names.
- Function signatures, search_path/configuration, direct effective execute results.
- Constraint and trigger names.
- Server version and target identity.
- Any implementation comments or secret-like text accidentally placed in object configuration.

Keep the raw export access-controlled. Create a separate redacted copy; preserve
all target identity, migration-marker, ACL, owner and state fields needed for
review.

## Local validation

```powershell
Get-FileHash '.\supabase\audits\SQL_EDITOR_IDENTITY_PREFLIGHT.sql' -Algorithm SHA256
Get-FileHash '.\supabase\audits\FINAL_PRODUCTION_METADATA_COLLECTION.sql' -Algorithm SHA256

powershell.exe -NoProfile -ExecutionPolicy Bypass `
  -File .\supabase\audits\validate-production-baseline-preparation.ps1 `
  -EvidenceCsv '<approved-output-path>'
```

Fail if target identity, required sections, duplicates or contradictions are malformed.
A privileged result remains valid catalog evidence but is not proof of least-privilege permissions.

## Sufficiency boundary

This collector is sufficient for:

- Migration preflight presence/absence comparison.
- Public Booking source/ACL/effective-execute comparison.
- Role and membership shape comparison.
- Constraint/trigger/extension presence checks.
- Identifying missing or drifted metadata that blocks the ordered migrations.

This collector is not sufficient for:

- Canonical schema restoration.
- Exact full function bodies or all dependencies.
- Complete all-object DDL, default ACL state or unrelated grants.
- Auth/Storage managed-object equivalence.
- A claim of full Production compatibility.

Those claims require the separately approved owner-controlled, data-free
schema-only export and isolated restore/rehearsal described in
`PRODUCTION-SCHEMA-ONLY-EXPORT.md`.

## Minimum next operator action

Approve one metadata collection run and deliver the raw CSV only to the approved
evidence destination. The subsequent required action, if staging rehearsal is
approved, is a separately authorized genuine schema-only dump plus role manifest;
the collector is not that dump.
