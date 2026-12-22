# Production baseline compatibility preparation

Status: preparation only. No hosted database was contacted. This packet does
not establish Production compatibility or authorize export, rehearsal, staging,
or migration execution.

## Remaining evidence from the supplied catalog

| Evidence class | Supplied status | Missing or not canonical | Safe reconstruction? |
|---|---|---|---|
| Target identity | Not identified | Exact Production project ref, database name, region, server major/minor, operator, approval | No; control-plane evidence required |
| Schema object identity | Relations, markers, selected definitions | Complete DDL, exact SQL body text, comments, generated expressions, owners, default ACL state | Synthetic subset only; no full reconstruction |
| Relations/columns | Key public/phase2 relations and columns | Exact all-column list, serial/identity/sequence metadata, generated/default expressions for unrelated dependencies | Synthetic baseline may cover reviewed prerequisite subset |
| Constraints/indexes | Key names/types | Exact expressions, deferrability, partial predicates, GiST options, all validation state, ordering | Only canonical DDL captures exact semantics |
| RLS/policies | Key policies reported | Exact `USING`/`WITH CHECK`, role arrays, FORCED RLS, policy definitions for all scoped objects | Synthetic fixture can mirror reviewed shape; not canonical proof |
| Functions | Names, security marker, selected bodies | Exact SQL/PL/pgSQL bodies, volatility, owner, search_path, proconfig, overload signatures, ACL/dependencies | Synthetic fixtures may emulate reviewed contract; only DDL/dump proves exact body |
| Triggers | Key trigger names/presence | Exact timing/level/events/ordering/function bodies/enabled state | Synthetic fixtures may mirror known dependencies; not canonical proof |
| Roles/memberships | Selected booking role flags/memberships | Complete effective membership/SET/INHERIT/admin/grantor state, managed-role semantics, direct/effective ACL | Catalog collector can close gap, but no grant proof is created |
| Extensions | `btree_gist` 1.7 reported | Exact extension schema/version/dependencies and target availability | Local catalog collector can verify; target install is a separate approval |
| Public Booking predecessor | 9-column shape, ACL and source/check reported | Exact view/function dependencies, full direct ACL, function body escaping, dependent objects | Narrow reconciliation SQL plus DDL/dump for canonical proof |
| Migration history | Relation absent | Exact ledger presence/version rows for the approved target | A read-only, separately approved narrow privilege/SQL result is required; exact rows must not be invented |
| Auth/Storage | Explicitly excluded | Managed Auth and Storage definitions/grants outside dump scope | Genuine target dump plus target managed system objects or no claim of canonical equivalence |
| Staging baseline | Not available | Reviewable sanitized DDL, raw/sanitized hashes, restore evidence | Genuine schema-only dump/approved staging restore only |

## What can be reconstructed locally

These can be reproduced only as synthetic disposable fixtures:

- Public/phase2/private prerequisite table names and reviewed key columns.
- The observed public booking function contract and 9-column predecessor.
- Business Type and Admin absent-object preconditions.
- Booking role stubs and the reviewed role membership shape.
- Trainer, series, and registration tables/guards needed for local test fixtures.
- Forward-migration transaction ordering and preflight negative cases.

These reconstructions are test harnesses, not Production schema state.

## What requires a genuine schema-only dump

The following are not safely derived from the Markdown catalog inventory:

- Complete DDL for `public` and `phase2_private`.
- Exact function source, overloads, owners, search_path, volatility, and SQL bodies.
- All constraints, indexes, partial predicates, GiST excludes, deferrability,
  validation state, and default expressions.
- Exact object ACL and default ACL state needed for a semantic baseline.
- Managed dependency behavior around `auth.uid()` and Supabase-managed objects.
- Unrelated object dependencies that could cause restrictive DROP to fail.
- Canonical equivalence of the target schema for migration rehearsal.

A schema-only dump must still be sanitized, reviewed, hashed, and restored into
an isolated environment. It must not include table rows or migration-history
rows. `pg_dump --schema-only` and the dump privilege boundaries are detailed in
[PRODUCTION-SCHEMA-ONLY-EXPORT.md](./PRODUCTION-SCHEMA-ONLY-EXPORT.md).

## Missing metadata focused collector

Operator approval is required before use. Execute
[FINAL_PRODUCTION_METADATA_COLLECTION.sql](./FINAL_PRODUCTION_METADATA_COLLECTION.sql)
in SQL Editor as the approved catalog-view identity. It returns only catalog
metadata: target identity, role/membership flags, relations, columns,
constraints, indexes, RLS policies, triggers, reviewed functions, relation/function
ACLs, extensions, and migration ledger relation presence. It does not read
customer, booking, appointment, Auth, Storage, or migration-history rows.

Before export:

1. Confirm the exact Production project ref, database, server major version,
   operator, audit window, approval reference, and evidence destination from
   the trusted control plane.
2. Confirm the SQL Editor identity is authorized only for metadata collection.
   Record `current_role`, `session_role`, superuser/BYPASSRLS flags, and effective
   write capability. Privileged catalog visibility is not limited-role proof.
3. Run the collector once. Export the complete result set to an approved
   access-controlled folder. Preserve raw hash and script hash.
4. Review function definitions, comments, ACLs, and owner names for secrets.
5. Create a separately reviewed redacted copy; do not redact target identity or
   migration marker evidence.

## Automated comparison behavior

Use [validate-production-baseline-preparation.ps1](./validate-production-baseline-preparation.ps1)
after a synthetic or approved evidence fixture exists. It validates:

- Exactly six forward migration files and exact pinned hashes, including the
   `current_auth_uid()` repair between Business Type and Admin.
- Lexical migration order.
- Exclusion of historical September versions.
- Required catalog evidence sections and target JSON fields.
- Role/membership, public policy, source-column, ACL, and prerequisite evidence.
- Fail-closed rejection of missing, duplicated, contradictory, or synthetic-as-Production evidence.

The script does not claim hosted compatibility and does not execute migrations.

## Minimum operator action

Authorize and deliver one of these, separately from this catalog audit:

> Owner-operated, data-free schema-only export from the exact named Production
> project, for local review and isolated rehearsal. It must contain only the
> reviewed application schemas/objects and role dependency manifest, omit Auth,
> Storage, table rows, and migration-history rows, include raw/sanitized hashes,
> and require a separate approval before Staging restore or migration execution.

Until that artifact is delivered, Staging rehearsal must remain NO-GO.
