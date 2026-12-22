# Pilot staging bootstrap readiness

For an empty Staging application schema, use the focused
[STAGING_EMPTY_SCHEMA_BOOTSTRAP_PLAN.md](./STAGING_EMPTY_SCHEMA_BOOTSTRAP_PLAN.md)
for the sanitized baseline restore gates, six-migration order, and Auth test
requirements. This packet remains preparation only.

## Readiness decision

**Do not bootstrap or migrate the hosted staging project yet.** The supplied
staging ref is `xcydfltaqgqlfwmhdssd`. The user identified Production as
`pgcfqexwnzbonydtyiey`, which matches the repository-local link and differs
from the supplied staging ref. This is owner-supplied identity, not a live
control-plane verification. Verify both projects' names and refs in the trusted
Supabase control plane before any hosted staging action. This preparation made
no hosted connection and did not verify either project's live state.

The supplied `C:\Users\shach\Downloads\booking_hosted_schema_inventory_app_scope.txt`
is a metadata export, not executable or restorable schema DDL. It inventories
the application scopes and required Phase 2A/2B metadata, but it is insufficient
by itself to recreate a faithful Supabase baseline. No customer, appointment,
Auth, or token rows are required or to be copied.

## Evidence and baseline coverage

The supplied inventory is a Markdown rendering of a SQL Editor catalog query.
It identifies eight application relations (`profiles`, `services`,
`appointments`, `customers`, and four `phase2_private` relations), columns,
constraints, indexes, policies, functions, triggers, role/membership/grant
metadata, and extensions. The reported `btree_gist` version is 1.7. It reports
the 9-column predecessor for `public_booking_catalog`, the
`cancellation_notice_hours` source column/check, and its observed
`PUBLIC`/`service_role` grants. It reports the migration-history relation
absent.

The inventory does **not** provide a canonical `CREATE` script or a restorable
dump, does not identify its source project ref, and explicitly excludes Auth
and Storage system object definitions and unrelated system grants. It cannot
prove that a staging project has the same schema, managed roles, extension
availability, or API configuration. The migration history absence is evidence
for that capture only; it is not permission to insert historical versions.

| Forward migration | Inventory-backed prerequisites | Remaining staging bootstrap/verification |
|---|---|---|
| `20261029110000` catalog correction | `profiles`, `services`, 9-column catalog predecessor, cancellation source column/check, executor profile RLS/read boundary, booking roles, and the observed ACL shape are reported. | Reconstruct exact predecessor DDL/security attributes from an owner-reviewed sanitized schema-only source, then verify the target's function dependencies and exact role-membership/grant state. The Markdown body rendering is not a restore source. |
| `20261029120000` Business Type | Phase 2B roles/functions, executor profile policy, and Phase 2A appointment constraints are reported; `business_type` and its guard are absent. | Reproduce all base-table definitions and exact `booking_executor` membership state; confirm the staging `postgres`/`supabase_admin` role semantics match the migration preflight. |
| `20261029130000` Auth UID wrapper | `auth.uid()` exists in the managed Auth schema; `phase2_private.current_auth_uid()` is absent from the Production schema-only archive. | Verify `auth.uid()` returns uuid, booking roles/flags and exact `booking_executor` membership, and that executor lacks `auth` schema USAGE. No Auth users are needed. |
| `20261029160000` Admin | Requires Business Type objects, the corrected 10-column catalog, `public_available_slots`, restricted profile writes, and the Auth UID wrapper. Admin objects are reported absent. | Validate effective and direct profile grants, wrapper owner/SECURITY DEFINER/search_path/EXECUTE boundary, and function/role owner mapping. Never copy Auth records. |
| `20261030110000` Trainer MVP | Requires `customers`, Phase 2B lock/slot/write-gate functions and triggers, `btree_gist`, Business Type and Admin guard constraints; Trainer tables are reported absent. | Verify exact table/index/constraint/policy/grant/trigger definitions and stage extension/managed-role behavior. Use only synthetic rows if a test requires rows. |
| `20261030140000` series listing | Requires Trainer tables and absence of the series-listing function. | Verify owner/security/search-path/EXECUTE boundary and that only the next migration is pending. |

The inventory's relation metadata is useful for comparison but cannot substitute
for a DDL source: object ownership, SQL body escaping, managed Supabase
dependencies, and default privileges must be validated against a canonical,
sanitized schema-only artifact. The current isolated harness is synthetic and
does not recreate every hosted Auth/storage object or unrelated grant.

## Safe schema-only bootstrap source

Before any staging write, obtain a separately approved, owner-produced
schema-only artifact from the authoritative baseline. This task did not connect
to Production to generate one. The artifact must:

1. Contain DDL only for the required application schemas (`public` and
   `phase2_private`), their required functions/triggers/policies/indexes,
  extension declarations, and only the reviewed role/grant metadata needed by
  the six migrations.
2. Contain no `COPY`, `INSERT`, data-only sections, customer/booking/Auth/token
   records, production passwords, secret values, Supabase service keys, or
   production connection strings. Do not export the Auth or Storage data/schema
   as part of this package; use the staging project's managed system schemas.
3. Be reviewed for function bodies, default expressions, comments, owner and
   ACL statements for embedded secrets and unintended definer/privilege state.
   Keep staging secrets and `booking_api` credentials newly generated for
   staging, outside the artifact and command history.
4. Omit `supabase_migrations.schema_migrations` and all migration-history
   inserts. The first approved CLI push from the forward-only workdir should
   create history and record only the migration versions actually executed.
5. Be restored first into an isolated local PostgreSQL 17 rehearsal and
   compared to the supplied inventory's catalog metadata. The inventory itself
   is not SQL and must never be executed or piped into psql.

Do not use the Phase 2A/2B proposal files as a staging bootstrap. They are
review artifacts, Phase 2A contains production-bound evidence, and they are
not the versioned schema-only source for this release. Do not reset or drop an
existing staging project to make it fit; inspect and stop on unexpected
objects or data. Any staging reset/replacement needs its own explicit
authorization.

## Staging-only package

Use the staging-target-recording wrapper to generate a clean CLI workdir. It
records the user-supplied staging ref in `staging-target.json`, compares it
against available local link metadata without using that link, verifies the
inventory and migration hashes, and includes only the selected forward
migration prefix. Supabase CLI does not consume `staging-target.json`; it is
evidence, not an enforced destination lock. Always pass the exact staging ref
as `--remote` and verify the CLI `Target:` output before any future apply. The
wrapper does not connect to either project.

```powershell
$ErrorActionPreference = 'Stop'
$inventory = 'C:\Users\shach\Downloads\booking_hosted_schema_inventory_app_scope.txt'
$version = '20261029110000'
$package = "C:\secure-release\staging-$version"
if (Test-Path -LiteralPath $package) { throw 'Choose a new package directory.' }
powershell.exe -NoProfile -File 'supabase\audits\prepare-staging-release.ps1' `
  -InventoryPath $inventory -OutputPath $package -ThroughVersion $version
if ($LASTEXITCODE -ne 0) { throw 'Staging package preparation failed.' }
powershell.exe -NoProfile -File (Join-Path $package 'operator\verify-staging-package.ps1') `
  -PackagePath $package `
  -SupabaseCliPath 'C:\Users\shach\.copilot\tools\supabase-cli-3.1.0-windows-amd64\supabase.exe'
if ($LASTEXITCODE -ne 0) { throw 'Staging package verification failed.' }
Get-Content -LiteralPath (Join-Path $package 'staging-target.json')
Get-ChildItem -LiteralPath (Join-Path $package 'supabase\migrations') -File |
  Sort-Object Name | Get-FileHash -Algorithm SHA256
```

Generate a new package for each cumulative `ThroughVersion` stage. Never point
the CLI at the repository root or use `--include-all`, `db pull`, or
`migration repair`. The package manifest marks `deployable=false`: the supplied
catalog inventory is not a schema baseline. Do not bootstrap or apply migrations
until the reviewed sanitized schema-only DDL and dependency manifest have been
added through a separately reviewed process.

The package includes the read-only staging integration script
`operator\verify-staging-readonly.ps1`. After deployment is separately
authorized, load staging-only Auth JWTs and fixture identities into the local
process environment through an approved secret manager (never command
arguments or repository files). Verify the Vercel app origin in the control
plane, then run `operator\verify-staging-readonly.ps1
-ConfirmStagingAppOrigin` from an isolated PowerShell process. It verifies email-confirmation settings,
confirmed test accounts, owner/cross-tenant profile RLS, admin RPC decisions,
and unauthenticated admin routes without app writes.
Required process environment names are `STAGING_SUPABASE_URL`,
`STAGING_SUPABASE_ANON_KEY`, `STAGING_APP_ORIGIN`, `STAGING_OWNER_A_JWT`,
`STAGING_OWNER_A_ID`, `STAGING_OWNER_A_SLUG`, `STAGING_OWNER_B_JWT`,
`STAGING_OWNER_B_ID`, `STAGING_OWNER_B_SLUG`, `STAGING_ADMIN_JWT`, and
`STAGING_ADMIN_ID`. The script never prints these values or response bodies.

The Vercel ingress rate-limit probe is separate and deliberately gated:
`operator\exercise-staging-ingress-rate-limit.ps1 -ConfirmStagingAppOrigin
-AllowEphemeralRateLimitWrites`.
It creates only rate-limit counter entries, and requires confirmation that the
target slug is a disposable staging fixture. It was not run; obtain explicit
approval for these staging-side counter writes before executing it. An actual
email confirmation round-trip likewise requires a separately approved
disposable signup and mailbox.

The repository includes [.env.staging.example](../../.env.staging.example) as
a placeholder-only key map. Keep it placeholder-only; never add credentials.
Inject real values locally through the approved secret manager. The packaged
`operator\verify-staging-env.ps1` validates environment values already injected
locally by an approved secret manager without printing any values. It enforces
the exact staging Supabase and direct database hosts, distinct public/server
keys, `booking_api`, `sslmode=verify-full`, a valid CA certificate, and
maintenance mode enabled. It cannot verify the Vercel control-plane project or
environment scope; confirm those settings independently before deployment.

## Staging operator gates and procedures

These are instructions for a later, separately approved staging operation. No
hosted command was executed as part of this preparation.

### 1. Target and empty-data preflight

- In the trusted control plane, verify the project name and exact ref
  `xcydfltaqgqlfwmhdssd`, and verify it is isolated staging, not Production.
  Confirm its database identity, PostgreSQL version, extension availability,
  and authorized operator. A local `supabase link` file is not proof of
  environment identity.
- Confirm the staging project is approved to receive the sanitized schema-only
  artifact. If it contains unexpected schema or data, stop; do not reset it.
- Use a staging-scoped connection only, with TLS verification and a staging
  `application_name`. Verify database/current role and read-only state before
  metadata inspection. Do not place credentials in command arguments, output,
  this repository, or evidence files.
- Compare the preflight catalog against the inventory and the corrected
  schema-only source: required roles and memberships; all four base relations
  and four private relations; `auth.uid()` from the stage's managed Auth
  schema; constraints/indexes/RLS/functions/triggers/grants; and `btree_gist`.
  Confirm no Trainer/Admin/Business Type target objects are already present.
- Confirm no customer, appointment, Auth, cancellation-token, or customer-hub
  token rows were imported. Use only owner-approved staging checks and retain
  aggregate/boolean results, never row contents.

### 2. Bootstrap and migration dry run

- Only after separate staging-write approval, restore the reviewed
  schema-only artifact into the isolated staging project. Do not create or
  repair migration history in this step.
- Prepare the stage-specific package for
  `20261029110000_public_booking_policy_catalog_correction.sql`.
- Run Supabase CLI `3.1.0` with `--workdir $package` and the explicit
  `--remote xcydfltaqgqlfwmhdssd` target, first with `db push --dry-run`.
  Verify the `Target:` line names this staging project and the pending list
  contains exactly the expected migration for that cumulative stage. If the
  CLI target, history state, or migration list differs, stop without applying.
- After approval of that exact dry-run, apply only that stage; inspect
  metadata-only postflight and the new version row. Continue in order:
  `20261029120000`, `20261029130000`, `20261029160000`, `20261030110000`,
  `20261030140000`. After each migration, rebuild a new cumulative package,
  dry-run, obtain the stage approval, apply, and complete postflight before
  advancing.
- Historical `20260930193000` and `20260930220000` are never in these
  packages. No fictional applied versions for the baseline or Phase 2A/2B
  proposals may be inserted.

### 3. Postflight and failure recovery

- After each successful stage, verify only that migration's exact history
  version and compare the expected metadata: column definitions/defaults,
  validated constraints, indexes, function signatures/owners/security/search
  paths, direct and effective grants, RLS policies, triggers, extension and
  temporary role privileges.
- Run that migration's focused SQL assertions with synthetic rows only.
  Continue to the next version only after staging owner acceptance.
- On failure, stop. Verify the failed version is absent and its transactional
  DDL/privilege changes rolled back; preserve logs. Do not delete history rows,
  replay prior migrations, or proceed to the next stage.
- If all earlier stages committed, preserve them. After the failure cause is
  resolved, rerun dry-run for only the missing version, then apply under
  separate staging approval. If migration SQL must change, issue a reviewed
  forward correction or a newly hashed package only if that migration has not
  been applied in any environment.
- A disposable staging project may be replaced only under explicit owner
  approval. Never use a Production restore or Production rollback as staging
  recovery.

### 4. Staging application and journey gates

Only after separate approval for staging writes and a staging deployment, use
staging-only secrets and test accounts. Verify the deployed origin, Supabase
URL and anon key refer to staging; use a staging-only server-side service role,
restricted `booking_api` connection and CA, and a distinct rate-limit secret.
Set the invitation `APP_BASE_URL` to the approved staging origin. Check that
the Auth confirmation and invitation redirects allow that origin and that
Vercel overwrites the trusted client-IP header. Never publish server secrets or
record tokens, credentials, phone numbers, or customer data in evidence.
Keep maintenance and the database write gate closed until the approved
postflight authorizes synthetic tests.

Record pass/fail and sanitized timestamps for these staging-only scenarios:

- Confirm signup by email, sign in, and verify that the authenticated owner
  creates only their own initially suspended profile. Attempt a duplicate slug,
  foreign profile insert/update, and direct activation as a different owner;
  verify the original profile is unchanged. Check immediate-session signup if
  that staging Auth configuration permits it.
- Test anonymous and ordinary-owner admin API and RPC requests, owner A
  accessing owner B's data and services, and owner status escalation. Only a
  separately provisioned staging admin may invite and activate a business.
- With synthetic salon and trainer data, race two bookings for one salon slot
  and more registrations than remaining trainer capacity. Verify exactly the
  available places succeed, and verify concurrent cancellation/replay consumes
  each token once. Check the salon cancellation deadline and a released trainer
  seat, including error responses.
- Verify owner settings persist and are visible only where intended, then test
  mobile/RTL booking, trainer, owner, and admin journeys. Check rate limiting
  at the actual ingress and fail-closed behavior on missing configuration.

The local SQL harness emulates claims and the browser journeys use mocks; neither
establishes hosted Auth, PostgREST, ingress, email delivery, or deployed
authorization behavior. Stop on any mismatch and keep the pilot closed.

## Remaining hard blockers and next safe action

1. **Production identity comparison:** the user identified the Production and
   staging refs and they differ. Verify both against the trusted control plane
   before any hosted action; the local link is not live verification.
2. **Faithful schema bootstrap source:** the provided metadata inventory and
   synthetic harness are not a canonical, complete schema-only restore. Obtain
   an owner-reviewed, data-free schema-only DDL artifact and role/grant
   manifest; this work did not access Production to create them.
3. **Staging current state and access:** stage database emptiness/schema,
   PostgreSQL compatibility, Supabase-managed role semantics, extension
   availability, and staging credentials have not been checked. Verify in the
   control plane/read-only preflight after the above approvals.

The exact next safe action is to verify both project identities in the trusted
control plane and obtain a reviewed, sanitized schema-only bootstrap artifact
for local rehearsal. Until then, do not connect to staging or run hosted CLI
commands.
