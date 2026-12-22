# Temporary schema-inspection login

## Result

The prepared `booking_schema_export_ro` role is intentionally limited to
`CONNECT` and `USAGE` on `public` and `phase2_private`. It has no password in
the SQL, no table/sequence/function grants, no role memberships, no object
ownership, and a 24-hour login expiry. The role-level
`default_transaction_read_only=on` setting is only a client-session safeguard;
the role attributes and effective privilege audit are the enforceable checks.
The database may independently grant `TEMP` to `PUBLIC`; this is temporary
session-object capability, not a persistent application-table write grant.

**This role cannot run the required `pg_dump --schema-only` export without
being granted table `SELECT`.** The isolated PostgreSQL 17.6 test proved that
the dump locks selected tables in `ACCESS SHARE` mode, and PostgreSQL rejects
that lock without `SELECT`. `REFERENCES` alone does not permit the lock.
Granting `SELECT` makes `pg_dump` succeed, but also allows this login to query
table rows directly; `--schema-only` does not constrain what the login itself
can read. The current policy therefore does not grant `SELECT`, and
`schema_export_gate.sql` fails closed before invoking `pg_dump`.

The inspected Production inventory reports the existing public
`public_booking_catalog(text)` SECURITY DEFINER function as executable by
`PUBLIC`. The role audit allows only that exact inventoried definition, owner,
result signature, and search path. Its body fingerprint is pinned to
`827B0FABC10F9E507D112D05033F0E2F`; any drift blocks the audit. This function
is a public business-catalog endpoint, not evidence that the full schema or
live project identity matches the inventory.

## Prepared SQL

- `create-production-schema-export-role.sql` creates a fresh login, sets its
  24-hour expiry and connection limit, and grants only database `CONNECT` and
  schema `USAGE`. It refuses to modify an existing role. It does not set a
  password.
- `verify-production-schema-export-role.sql` audits role flags, expiry,
  membership, ownership, effective read/write privileges, sequence access,
  and executable SECURITY DEFINER routines. It reports inherited database
  `TEMP` separately. A `PASS` means only that the login meets the reviewed
  metadata-only role profile, **not** that it can export with `pg_dump`.
- `revoke-production-schema-export-role.sql` revokes the role's grants in the
  target scopes and drops only this role. It does not use `DROP OWNED`; it
  fails rather than removing unexpected dependencies.

If an owner separately authorizes creating this temporary role for catalog
inspection, execute the creation SQL only in the verified Production project
through an approved administrator session. Set its password interactively with
psql's `\password booking_schema_export_ro` or the owner's approved secret
manager. Do not put a password in SQL, command arguments, shell history, chat,
or this repository. A credential file must remain outside Git with
operator-only ACLs. Run the verification SQL before any use and the revoke/drop
SQL immediately after the approved inspection. Expiry disables login but does
not remove grants or the role.

## Local test

From the repository root in PowerShell:

```powershell
powershell.exe -NoProfile -File 'supabase\audits\test-schema-export-role.ps1'
```

The test uses a newly created, named disposable PostgreSQL 17.6 container,
rejects reuse, and removes only that container. It tests direct DML denial,
row-read denial before `SELECT`, role-escalation denial, the effect of an
overridable read-only session setting on an executable SECURITY DEFINER
function, the export gate's TLS failure path, cleanup, and a real `pg_dump`.
The positive dump test temporarily grants `SELECT` only inside that disposable
database, verifies the dump excludes fixture rows, and verifies that the same
grant permits direct row reads. Those test grants are never applied to a hosted
database.

## Required Production decision

Do not grant table `SELECT` to this login under the metadata-only/no-broad-data
access requirement. The safe alternative is for the database owner to produce
and review a schema-only DDL artifact through an already trusted
owner-controlled export path, with the exact Production project/database
verified, `sslmode=verify-full`, a private encrypted destination, no `pg_dump`
data flags, and no global-role or database dump. Transfer only the sanitized
DDL and dependency manifest to the approved local rehearsal environment.

That owner-operated export and delivery require separate explicit Production
approval. No role SQL, password setup, connection, export, or hosted change was
performed while preparing these artifacts.
