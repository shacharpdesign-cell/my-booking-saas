# Production schema-only export for staging

## Status and scope

This is a prepared procedure only. It has **not** connected to Production or
Staging, run `pg_dump`, restored a schema, or executed migrations. A separate
authorization naming the verified Production ref, read-only operator, time
window, and secure evidence location is required before following the
Production commands below.

The installed Supabase CLI v3.1.0 is not a substitute for the dedicated
read-only `pg_dump` client in this procedure. Its schema dump forces
`--role postgres`, and some remote credential paths create a temporary role.
See [SUPABASE-CLI-SCHEMA-EXPORT.md](./SUPABASE-CLI-SCHEMA-EXPORT.md).

Local PostgreSQL 17.6 testing established that `pg_dump --schema-only`
requires effective table `SELECT` to take `ACCESS SHARE` locks. That same
privilege lets the login read table rows directly. The prepared
`booking_schema_export_ro` profile deliberately has no `SELECT`, so it cannot
run this dump. The export gate is intentionally fail-closed; do not grant
`SELECT` or weaken it to force success. See
[BOOKING-SCHEMA-EXPORT-ROLE.md](./BOOKING-SCHEMA-EXPORT-ROLE.md).

The destination is Staging ref `xcydfltaqgqlfwmhdssd`. Verify in the trusted
Supabase control plane that this is the intended isolated Staging project and
that the Production project ref is different. The repository's local Supabase
link is not proof of Production identity.

The export is plain-text DDL for the `public` and `phase2_private` schemas,
including application tables, constraints, indexes, functions, triggers,
policies, object owners, and object ACL statements. The dump is schema-only;
roles and memberships are cluster-global and are **not** exported by
`pg_dump`. The operator must prepare a separate, reviewed role-dependency
manifest. This procedure never uses `pg_dumpall`, `--create`, or a global-role
dump.

The export deliberately does not select `auth`, `storage`, or
`supabase_migrations`. It must not create, replace, or restore Supabase-managed
Auth/Storage schemas, their data, built-in roles, or migration history. DDL
references to `auth.uid()` and `auth.users` may remain; those dependencies must
resolve to the Staging project's existing managed Auth objects. Extension
definitions are excluded and must be confirmed/installed separately in the
target project under its own approval.

## Prerequisites and safeguards

1. **Identity and authorization:** an owner verifies both project refs in the
   trusted control plane and authorizes a one-time schema-only export through
   an existing owner-controlled database access path. Do not infer Production
   from the local link, an inventory, or a project display name alone.
2. **Account boundary:** the proposed metadata-only login has no row-read
   grants, but that is insufficient for `pg_dump` because PostgreSQL requires
   table `SELECT` for dump locks. Do not use this login for the dump and do not
   grant it `SELECT` under the no-broad-data-access requirement. A schema-only
   dump must instead be produced through a separately approved,
   owner-controlled export process. Do not use `service_role` or a service-role
   key.
3. **TLS and endpoint:** verify the direct database host, database name, port,
   owner-controlled access path, and trusted CA certificate through the
   approved control plane. Use `sslmode=verify-full`. Do not use a pooler
   endpoint unless the database owner has verified it supports the required
   `pg_dump` behavior.
4. **Client:** use the official PostgreSQL `pg_dump` client matching the
   server's major version; record both versions. Do not use a client older than
   the server. `pg_dump` obtains a consistent catalog snapshot and takes
   `ACCESS SHARE` locks on selected relations; schedule appropriately and stop
   if it causes operational impact.
5. **Evidence handling:** work only in a newly created, access-restricted,
   encrypted directory outside the repository and synced folders. Treat the
   raw dump as confidential schema source code: function bodies, defaults,
   comments, object names, and ACLs can reveal sensitive implementation
   details even though table rows are excluded.
6. **No staging write:** this procedure ends after local disposable-PostgreSQL
   validation. A sanitized artifact is not permission to restore it to
   Staging. Staging inspection, bootstrap, and migration execution require
   separate approvals.

Official option semantics: [PostgreSQL 17 `pg_dump`](https://www.postgresql.org/docs/17/app-pgdump.html).
In particular, `--schema-only` excludes table and large-object data;
schema filtering does not automatically include dependencies in other
schemas. The explicit `--exclude-extension='*'` also means extensions must be
available in the local rehearsal/target independently.

## Local client and connection templates

The supplied, hash-verified inventory recorded server version `17.6`, but it
does not identify the source project and is not evidence of the current
Production server version. Verify the actual major version before export. An
EDB PostgreSQL 17.6 Windows client archive, linked from the
[PostgreSQL Windows download page](https://www.postgresql.org/download/windows/),
was verified using the publisher-provided
[archive SHA-256](https://github.com/EnterpriseDB/edb-installers/issues/744)
`d378882abd001a186735acd6f6ba716bca6ccd192e800412d4fd15ed25376b3e`.
The locally installed `psql.exe` and `pg_dump.exe` are under
`C:\Users\shach\.copilot\tools\postgresql-17.6-1-windows-x64\pgsql\bin`.
PostgreSQL 17 `pg_dump` must not be used if the live server major is newer.

Credential-free templates are at
`C:\Users\shach\.copilot\schema-export\production-templates\pg_service.conf`
and `pgpass.conf`, outside Git. Their directory and files were checked for
operator-only allowed ACL entries. The protected service file contains the
configured direct Production host, port 5432, database `postgres`, proposed
login name `booking_schema_export_ro`, and protected CA path. The password file
has comments only. No credential was supplied and the role has not been
provisioned; the login name in the template is not proof that it exists or is
approved.

In the trusted Supabase Dashboard, select the owner-confirmed Production
project `pgcfqexwnzbonydtyiey` (not Staging `xcydfltaqgqlfwmhdssd`) and use
its **Connect** dialog for the direct host, port, and database name. Verify
the exact direct host `db.pgcfqexwnzbonydtyiey.supabase.co` against that
dialog; stop on mismatch. Use a pooler only if separately approved and its
project mapping and `pg_dump` compatibility have been verified. Obtain the
live server major version and TLS CA requirements from the project's trusted
database information or operator. Do not reset a password or create a role.
Supabase's [connection guide](https://supabase.com/docs/guides/database/connecting-to-postgres)
directs the operator to download the project server root certificate from
Database Settings and configure both `sslmode=verify-full` and `sslrootcert`.
The operator-downloaded `prod-ca-2021.crt` was copied to the protected export
directory, checked for CA signing capability and validity, and matched by DER
to Supabase's published CA. The local certificate store reported that root as
untrusted without explicitly allowing an unknown root; libpq is configured to
use the CA file explicitly. This offline check cannot establish which CA the
current Production server uses or verify its certificate and hostname; those
checks require an approved `verify-full` connection. The direct host may require
IPv6 or the provider's IPv4 add-on. Do not switch to a pooler without separate
verification and authorization; the existing automated gate accepts only the
direct host.

The service file is configured locally with `sslmode=verify-full` and the
reviewed CA path, but it targets the proposed metadata-only role. The password
file is empty by design. Do not populate it, run the preflight, or connect to
Production under this role for the proposed dump. Any owner-operated export
must use the owner's separately authorized existing access path and secure
credential process, not these role credentials.

The prepared [role verification SQL](./verify-production-schema-export-role.sql)
is for a separately approved metadata-inspection use only. It has not been run
against Production. The [export gate](./schema_export_gate.sql) intentionally
blocks the metadata-only role because `pg_dump` requires row-read privileges.

## Fail-closed export runner (intentionally blocked)

[export-production-schema.ps1](./export-production-schema.ps1) uses the
locally installed PostgreSQL 17.6 clients and protected templates above. It
pins the Production identity, TLS CA, credential-file format, client hashes,
and output protections. It is intentionally blocked by the gate for this
metadata-only role because a successful `pg_dump` would require row-read
privileges. Do not run it against Production or change the gate to bypass that
conflict.

The runner is retained as a fail-closed safeguard. It does not establish that
the role exists, authorize any connection, certify a dump, or authorize a
restore. Follow section 4 only after a separately approved owner-operated
schema-only artifact is delivered for local review
and section 5's local-only rehearsal after an actual dump exists. Do not copy
the raw dump or its diagnostics into Git.

## Owner-operated export approval (not performed)

Do not populate `pgpass.conf`, provision this proposed role, or run the
repository export script for this purpose. No Production credential is present,
and the proposed role cannot perform the dump without broad row-read access.
The exact remaining decision is whether the Production owner authorizes a
trusted operator to produce **only** a schema-only DDL export from the verified
Production project, using an already approved owner-controlled database
credential and `sslmode=verify-full`. Do not create a role, grant table
privileges, or change hosted permissions for this alternative.

If that operation is approved, the operator should verify the project ref,
database, and PostgreSQL client/server major versions in the trusted control
plane; use the approved encrypted, access-restricted evidence location; export
only `public` and `phase2_private` as schema (no table data, global roles, or
database creation); and privately deliver the raw DDL for independent review.
Do not use `pg_dumpall`, `--create`, or any data-dump option. The owner must
confirm that this existing authorized process is read-only and operationally
safe; the local artifacts do not execute or validate it against Production.

The supplied service file's TLS mode and CA fingerprint have only been
verified locally. There has been no TLS handshake, certificate hostname check,
live schema check, role check, or Production export. After the owner-approved
artifact is securely delivered, sections 4 and 5 describe local review and
disposable restoration; they do not authorize any hosted writes.

## 4. Review and sanitize before any local restore

Keep the raw file immutable and private. Create a separate
`production-app-schema.sanitized.sql` by manual, reviewed editing; never
automatically run broad regex substitutions on SQL. Have a second reviewer
compare the sanitized file with the raw hash, the current catalog evidence,
and the migration preflights. Record the raw and sanitized SHA-256 hashes and
reviewer/date in a separate evidence manifest that contains no SQL bodies or
credentials.

Sanitization checklist:

- Retain only required application objects in `public` and `phase2_private`:
  table/type/sequence definitions, constraints, indexes, functions, triggers,
  RLS enablement and policies, and reviewed per-object grants/owners.
  Remove unrelated Supabase-managed objects even if they are in `public`.
- Remove `CREATE SCHEMA public` and `ALTER SCHEMA public OWNER ...` if present;
  Staging owns its managed `public` schema. Do not import Production's
  `GRANT/REVOKE ON SCHEMA public` or default-privilege statements. Review and
  provision the minimum Staging-specific schema privileges separately.
- Remove all `COMMENT ON` statements unless individually reviewed and
  explicitly required. Comments, function bodies, and default expressions
  can contain secrets or environment-specific values; search and manually
  inspect every function body, default, owner, ACL, `SECURITY LABEL`, and SQL
  literal. Never assume a pattern scan proves that a secret is absent.
- Remove every extension declaration/object. Preserve only an extension
  requirement manifest (name/version/schema) for owner review; ensure Staging
  already provides required extensions or separately approve a Staging
  extension install.
- Preserve `auth.uid()` and `auth.users` references only as dependencies on
  the target's existing managed Auth objects. Do not create/alter `auth`,
  `storage`, managed API schemas, Supabase roles, Auth tables, or storage
  objects from this export.
- Keep object ACLs only after comparing every grantee/grantor with roles
  present in Staging. Do not create managed roles or copy Production role
  memberships. Reconcile `ALTER ... OWNER` targets too: a `SECURITY DEFINER`
  function must retain its reviewed least-privilege owner (for example
  `booking_executor`), not silently become owned by the restore operator.
- `pg_dump` does not export global role definitions or memberships. Make a
  separate role-dependency manifest from the inventory and sanitized SQL.
  Identify managed roles (`postgres`, `supabase_admin`, `anon`,
  `authenticated`, `authenticator`, `service_role`) as target-provided and
  verify them; never recreate them. Custom roles such as `booking_executor`
  and `booking_api` require explicit review and Staging-only provisioning.
  `booking_api` must receive a newly generated Staging credential through the
  approved secret manager; never copy a Production password. Do not include
  role passwords, database settings, connection values, project secrets, or
  any migration-history rows in either artifact.
- Confirm the file contains only DDL and reviewed ACL/owner statements.
  `--schema-only` prevents table data from being dumped; do not infer absence
  of secrets from that guarantee. Do not reject or remove DML text inside
  reviewed function bodies solely because the functions legitimately write
  application data when later called.

An unreviewed dump is not eligible for restoration. If exact role memberships,
owners, grants, or a function body cannot be reconciled from the supplied
catalog evidence, leave that item unresolved and request the minimum additional
metadata-only evidence; do not guess or copy global state.

## 5. Local disposable-PostgreSQL validation (later, not run here)

Run only after the sanitized file and role manifest receive independent
review. This rehearsal uses a fresh PostgreSQL 17.6 container with no network,
published ports, or persistent volume. It is not the repository's synthetic
Phase 2 harness, and it does not connect to Supabase.

Use a unique disposable container name; never reuse an existing container.
Prepare a local-only fixture SQL file outside the repository containing only
the minimum managed-role stubs, custom-role stubs with no passwords, and
synthetic Auth compatibility objects (`auth.users(id uuid primary key)` and
`auth.uid()`). Install only the reviewed required extensions available in the
container. Do not put production rows or copied role credentials in fixtures.

For this DDL-only rehearsal, use
[local-role-auth-fixture.sql](./local-role-auth-fixture.sql), which creates
only empty, synthetic role/Auth objects and `btree_gist`. Adjust role
attributes only to satisfy the independently reviewed DDL's owner/grantee
dependencies; do not copy Production memberships or passwords. The
`auth.uid()` stub intentionally returns no user. Keep the fixture local-only;
it is not a Supabase emulator.

`postgres` is created by the PostgreSQL image. Add only other target-provided
role stubs or extensions required by the reviewed DDL. This fixture is not a
Supabase emulator and does not establish that the real Staging managed roles
or extensions are compatible.

```powershell
$ErrorActionPreference = 'Stop'
$container = 'booking-schema-export-review-replace-with-unique-id'
$tag = 'postgres:17.6'
$image = & docker image inspect --format '{{.Id}}' $tag
if ($LASTEXITCODE -ne 0 -or $image -notmatch '^sha256:[0-9a-f]{64}$') {
  throw 'Obtain and verify the approved PostgreSQL 17.6 image before the rehearsal.'
}
$fixture = (Resolve-Path 'supabase\audits\local-role-auth-fixture.sql').Path
$sanitized = 'D:\secure-release\booking-schema-export-review\production-app-schema.sanitized.sql'
if (-not (Test-Path -LiteralPath $fixture -PathType Leaf)) { throw 'Reviewed local fixture is missing.' }
if (-not (Test-Path -LiteralPath $sanitized -PathType Leaf)) { throw 'Reviewed sanitized DDL is missing.' }
docker run --detach --rm --name $container --network none $image
if ($LASTEXITCODE -ne 0) { throw 'Could not start isolated PostgreSQL.' }
$ready = $false
for ($attempt = 0; $attempt -lt 60; $attempt++) {
  docker exec $container pg_isready -U postgres | Out-Null
  if ($LASTEXITCODE -eq 0) { $ready = $true; break }
  Start-Sleep -Seconds 1
}
if (-not $ready) { throw 'Disposable PostgreSQL did not become ready; stop this container.' }

docker cp $fixture "${container}:/tmp/local-role-auth-fixture.sql"
if ($LASTEXITCODE -ne 0) { throw 'Could not copy local fixture.' }
docker exec $container psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres `
  -f /tmp/local-role-auth-fixture.sql
if ($LASTEXITCODE -ne 0) { throw 'Local fixture setup failed.' }

docker cp $sanitized "${container}:/tmp/production-app-schema.sanitized.sql"
if ($LASTEXITCODE -ne 0) { throw 'Could not copy sanitized DDL.' }
docker exec $container psql -X -1 -v ON_ERROR_STOP=1 -U postgres -d postgres `
  -f /tmp/production-app-schema.sanitized.sql
if ($LASTEXITCODE -ne 0) { throw 'Sanitized DDL rehearsal failed; discard this container.' }
```

Copy and execute the [SQL Editor catalog inventory](./sql_editor_schema_inventory.sql)
against the local container. Review its output locally; it includes function
definitions and should not be shared without review.

```powershell
$inventory = (Resolve-Path 'supabase\audits\sql_editor_schema_inventory.sql').Path
docker cp $inventory "${container}:/tmp/sql_editor_schema_inventory.sql"
if ($LASTEXITCODE -ne 0) { throw 'Could not copy local inventory query.' }
docker exec $container psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres `
  -f /tmp/sql_editor_schema_inventory.sql
if ($LASTEXITCODE -ne 0) { throw 'Local catalog comparison query failed.' }
```

Compare columns, constraints, indexes, functions, triggers, policies, ACLs,
owners, and role dependencies against the reviewed source evidence. Confirm
the fixture created no Auth rows, the export created no application rows, and
no `storage` or `supabase_migrations` schema was imported. Do not run any
application migration as part of this DDL-only rehearsal.

After recording local results, stop only this unique test container; `--rm`
removes it and its writable layer. Do not use broad Docker cleanup commands:

```powershell
docker stop $container
```

If setup or restore fails, retain only the error and sanitized evidence needed
for diagnosis, then stop this specific container. Never retry against a hosted
endpoint.

## Remaining approval gates

Before any export: production-vs-staging project-ref confirmation; explicit
owner authorization for a one-time schema-only export through an existing
owner-controlled access path; verified endpoint and `sslmode=verify-full` TLS;
and secure local evidence storage. No new role, hosted grant, or password for
`booking_schema_export_ro` is required or approved.

Before any later Staging restore: approved sanitized DDL and role manifest;
successful independent local rehearsal; read-only inspection of the exact
Staging ref and current schema; confirmation of its managed Auth/Storage roles
and extension state; backup/recovery approval; and a separate explicit
Staging-write authorization. This file authorizes none of those operations.
