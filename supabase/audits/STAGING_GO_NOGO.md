# Staging GO/NO-GO gates

## Catalog audit versus canonical baseline

The SQL Editor inventory is a metadata audit and fingerprint, not a schema dump,
restorable baseline, or migration-history proof. It verifies names, marker
presence, ACLs, RLS, constraints, functions, triggers, roles, and migration
ledger relation visibility.

The canonical schema-only baseline for migration rehearsal must additionally be:

- A reviewed schema-only DDL export or verified staging restoration snapshot.
- Free of customer, booking, appointment, Auth, and token application rows.
- Preserved for exact owners, ACLs, constraints, indexes, RLS, functions,
  triggers, types, sequences, extensions, and managed-role differences.
- Sanitized manually; broad regex rewriting is not canonical.
- Restored only into an isolated staging/database environment.
- Compared with the audit evidence, migration preflights, and release package
  hashes before any migration execution.

A complete fingerprint does not prove migration deployment, exact function body,
object semantics, unrelated grants, Auth/system objects, or application rows.
A schema-only dump is therefore a separate gate, not a substitute for audit
execution and not authorization to deploy.

## Staging GO gates

All gates below must pass; one unresolved item is NO-GO.

1. **Authorized target identity**: project ref, database, region, operator,
   audit window, and evidence destination match trusted control-plane approval.
2. **Read-only evidence**: SQL Editor target identity is present, current role
   is not superuser, and complete inventory export validates locally.
3. **Catalog completeness**: required relation/column/constraint/index/policy/
   function/trigger/grant/role sections exist; partial evidence is NO-GO.
4. **Nine-section reconciliation**: all nine areas have explicit Complete, Absent,
   or Unknown results, and no Unknown is silently promoted to pass.
5. **Migration history**: exact ledger versions are obtained separately under
   approved narrow privileges or explicitly recorded unavailable. Missing history
   is NO-GO for applied-status claims.
6. **Canonical baseline**: approved schema-only DDL or isolated restored staging
   snapshot exists and is hash-reviewed, sanitized, and semantically compared.
7. **Local proof**: static, negative-security, Docker loopback, disposable SQL,
   local Supabase Auth/PostgREST, RLS, booking, Trainer, and Admin suites pass.
8. **Package proof**: pinned migration order and hashes pass `verify-staging-package.ps1`.
9. **Backup/recovery**: provider backup/PITR point is verified and restoration to
   an isolated environment is demonstrated before deployment approval.
10. **Hosted integration**: Staging-specific Auth accounts, owner/admin JWTs,
   PostgREST, and TLS/database constraints are verified only after deployment
   approval, not by the catalog audit.
11. **Change approval**: release owner explicitly approves Staging deployment,
   migration window, rollback, fixtures, and evidence destination.

## NO-GO conditions

NO-GO is mandatory for:

- No approved target identity or project-ref mismatch.
- Superuser or unverified SQL Editor identity.
- Missing, malformed, partial, duplicate, or redaction-incomplete evidence.
- Any migration history unknown or object fingerprint partial for a required gate.
- Catalog-only evidence used in place of schema-only baseline rehearsal.
- Any hosted role grant, migration, write, or deployment before separate approval.
- Unreviewed secrets in raw or shared evidence.
- Synthetic fixture payloads in the migration/release package.
- Missing backup/PITR or rollback evidence.

## Current decision

Local implementation and local integration are GO. Staging remains NO-GO until
an operator-approved SQL Editor/hosted catalog audit supplies target evidence,
the canonical schema-only baseline is obtained and sanitized, and a separate
Staging deployment approval is recorded.
