# Pilot schema-state baseline and forward-only release

This package records the supplied hosted catalog inventory as **evidence of
schema state**, not as a migration execution ledger. It does not assert that
either September 2026 migration ran. The inventory is a Markdown catalog export,
not a restorable schema dump; it does not identify the hosted project. No
hosted system was accessed or changed while preparing this package.

## Baseline decision

- The provided inventory reports no `supabase_migrations.schema_migrations`
  relation. Treat history as absent, not as an empty list of applied migrations.
- Do not create a baseline migration, insert historical versions, run
  `migration repair`, or run `db pull` to manufacture history.
- The package builder records the inventory SHA-256 and copies only the
  reviewed forward migrations below, through a selected version. It excludes
  both September migration files; therefore a first Supabase CLI push from this
  package cannot replay either historical file.
- Supabase documents that the first `db push` creates
  `supabase_migrations.schema_migrations`, applies local migrations, and adds a
  version row after each successful migration. Subsequent pushes skip recorded
  versions. It also documents that `db push` applies all local migrations.
  Consequently, never invoke `db push` from the repository root or any other
  workdir containing the historical migrations.

See the official [Supabase CLI `db push` reference](https://supabase.com/docs/reference/cli/supabase-db-push)
for the tracking behavior and flags.

This is a forward-only **release baseline**, not a fabricated schema migration
baseline. Each staged CLI push records only the next migration actually run by
that push. Existing Customer Information and Phase 2A/2B foundations remain
untracked by the CLI and are not represented as applied history.

## Historical SQL fingerprints

Preserve both historical files unchanged. These hashes identify source
snapshots only; they are not deployment receipts.

| Version | SHA-256 | Evidence/disposition |
|---|---|---|
| `20260930193000` Customer Information | `72df9978ae083fd0e50d8fbc4666c5a9ecf54891ea659c98ef005492cb2ac172` | Same hash in the inspected repository snapshots; deployment is asserted by documentation but no primary execution receipt was found. Excluded from the release package. |
| `20260930220000` Public Booking Policy | Original: `8fbf364deb57dfd90da783c2ae3a9b8fe34166839d9f7ddec5574daa84c7941e`; current repository version: `6687efebf282cac96350c72fee7705da663a50f5ed94ddd3c2ee9863d7e3a35a` | Later historical edit is preserved; hosted execution status is unknown. Both versions are excluded from the release package. |

## Ordered forward release set

The package builder pins and verifies these exact source hashes before copying:

| Order | Version and file | SHA-256 | Preconditions |
|---:|---|---|---|
| 1 | `20261029110000_public_booking_policy_catalog_correction.sql` | `42031577cb62c2c92e3046dbdc405c966697e2b7d809efe8dc943d497c8a5bca` | Exact observed 9-column predecessor, cancellation source contract, executor read boundary, role state, and ACL; restrictive function drop, function replacement, and ACL changes execute as the function owner; restrictive function drop must have no dependents. |
| 2 | `20261029120000_business_type.sql` | `43e0b171a96ce59d5667f8cfbb57484e5b9737ed1b27117776c547bdc8d6aa87` | Existing Phase 2B functions, RLS policy, and Phase 2A appointment constraints; correction postflight passes. |
| 3 | `20261029130000_current_auth_uid_wrapper.sql` | `c1f00c3d8b894a445bf89b94e367ae1573bc97590f887cee7c422819d7c20427` | Business Type committed; `auth.uid()` exists and returns uuid; `booking_executor` has no `auth` USAGE; wrapper absent; exact role flags validated. |
| 4 | `20261029160000_platform_admin_mvp.sql` | `b9d71056df8c231e4d212b3751b2acdf36ab6bf223ed9c7343f5a0ae28fd231d` | Business Type objects, corrected 10-column booking catalog, and Auth UID wrapper postflight; Admin objects absent. |
| 5 | `20261030110000_trainer_sessions_mvp.sql` | `60057c5e0be1c9f7cf3226c9bf40667cdfb13d6182b0ee97949ea22112d7c6ce` | Phase 2B, Business Type, Admin, Auth UID wrapper, and `btree_gist` prerequisites verified; Trainer objects absent. |
| 6 | `20261030140000_trainer_series_listing.sql` | `b952e8fd113e59d66a3c25f7827d983c4dfab9958f54fa5600a1ce044c1953f8` | Trainer tables and Auth UID wrapper installed; listing function absent. |

The migrations are ordered lexically by their version filenames in the isolated
package. Do not apply proposal SQL from `docs/phase-2a/` or `docs/phase-2b/`.

## Build and inspect the release package

Run from the repository root in Windows PowerShell. Use the already-collected
inventory; do not collect a duplicate inventory for this procedure. The script
requires the exact reviewed inventory hash and exact migration hashes, refuses
an existing output path, and emits a clean Supabase workdir with only these five
migrations.

```powershell
$ErrorActionPreference = 'Stop'
$inventory = 'C:\Users\shach\Downloads\booking_hosted_schema_inventory_app_scope.txt'
$release = 'C:\secure-release\pilot-forward-2026-11-14'
if (Test-Path -LiteralPath $release) { throw 'Choose a new, empty release path.' }
powershell.exe -NoProfile -File 'supabase\audits\prepare-forward-release.ps1' `
  -InventoryPath $inventory -OutputPath $release
if ($LASTEXITCODE -ne 0) { throw 'Release package preparation failed.' }
Get-Content -LiteralPath (Join-Path $release 'baseline-evidence.json')
Get-ChildItem -LiteralPath (Join-Path $release 'supabase\migrations') -File |
  Sort-Object Name | Get-FileHash -Algorithm SHA256
```

The output contains `supabase/config.toml`, the ordered prefix through the
selected version under `supabase/migrations/`, and `baseline-evidence.json`.
Generate a new workdir for each stage; never modify a previously reviewed
workdir. Do not add old migrations, proposal SQL, role scripts, seed files, or
other local changes.

## Operator gates and execution

The following steps require separate written change approval. First validate
the entire staged sequence in an explicitly authorized isolated Supabase
staging project. This runbook is not staging or production approval; production
requires its own change approval after staging evidence is accepted.

### Before connecting

1. Name the project ref, database, operator, change window, evidence destination,
   expected maintenance impact, and rollback decision-maker in the approval.
2. Verify the project ref and database identity in the trusted Supabase control
   plane. The inventory does not identify the project; do not infer it from
   local link state, `.env`, or a URL.
3. Confirm an approved backup/PITR restore point and prove a restore into an
   isolated project. Record restore-point ID and recovery objective. Never
   rehearse restore over production.
4. Confirm the five package hashes and exact pending migration list with the
   database owner. The unresolved September migration versions remain excluded
   and unrecorded; do not repair history for them.

### CLI dry run and apply

Use the Supabase CLI only with a generated staged workdir. Start with the first
forward migration only; after it passes postflight, generate the next cumulative
prefix. The first CLI push is expected to create the history table. Each
subsequent push skips versions recorded by the prior stage and applies exactly
the next migration. No workdir may include `20260930193000` or
`20260930220000`. Never use `--include-all`, `db pull`, `migration repair`, a
repository-root workdir, or an alternate migration directory.

```powershell
$ErrorActionPreference = 'Stop'
$inventory = 'C:\Users\shach\Downloads\booking_hosted_schema_inventory_app_scope.txt'
$projectRef = '<owner-verified-project-ref>'
$version = '20261029110000'
$release = "C:\secure-release\pilot-forward-$version"
$cli = 'C:\tools\supabase.exe'
if ((& $cli --version).Trim() -ne '3.1.0') { throw 'Expected pinned Supabase CLI v3.1.0.' }

powershell.exe -NoProfile -File 'supabase\audits\prepare-forward-release.ps1' `
  -InventoryPath $inventory -OutputPath $release -ThroughVersion $version
if ($LASTEXITCODE -ne 0) { throw 'Release stage preparation failed.' }

$securePassword = Read-Host 'Supabase database password' -AsSecureString
$passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
try {
  $env:SUPABASE_DB_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
  & $cli --workdir $release db push --remote $projectRef --dry-run
  if ($LASTEXITCODE -ne 0) { throw 'CLI dry run failed; stop without applying.' }
} finally {
  Remove-Item Env:SUPABASE_DB_PASSWORD -ErrorAction SilentlyContinue
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
  $securePassword.Dispose()
}
```

Inspect the CLI's resolved `Target:` line and pending migration list. It must
name the approved target and exactly one migration—the stage's `ThroughVersion`.
Any other target, historical version, roles/seed change, or unexpected file is
a hard stop. Preserve the dry-run output. Obtain explicit owner approval of that
exact output before applying:

```powershell
$securePassword = Read-Host 'Supabase database password' -AsSecureString
$passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
try {
  $env:SUPABASE_DB_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
  & $cli --workdir $release db push --remote $projectRef
  if ($LASTEXITCODE -ne 0) { throw 'CLI apply failed; stop and follow recovery.' }
} finally {
  Remove-Item Env:SUPABASE_DB_PASSWORD -ErrorAction SilentlyContinue
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
  $securePassword.Dispose()
}
```

Do not pass `--yes`; require the CLI's target/migration confirmation. Capture
stdout/stderr and the applied-version row. Complete and approve that migration's
postflight before building the next cumulative stage. Repeat in this exact
`ThroughVersion` order:

1. `20261029110000` — correction only.
2. `20261029120000` — correction and Business Type.
3. `20261029130000` — add the narrowly executable Auth subject wrapper.
4. `20261029160000` — add Admin.
5. `20261030110000` — add Trainer MVP.
6. `20261030140000` — add series listing.

Do not continue or rerun a failed command until its partial state and history
rows are inspected through an independently approved read-only check.

## Postflight and recovery

After each migration commits, stop before the next migration and collect
metadata-only postflight evidence:

1. Verify the exact version row was added for the migration just run; do not
   infer success from matching objects.
2. Compare the migration-specific catalog contract: columns/defaults/checks,
   functions and result signatures, owner/security/search path, effective and
   direct grants, RLS policies, indexes/constraints, triggers, and temporary
   role membership/CREATE privileges.
3. Run its isolated SQL assertions and capture the outcome. Do not read
   customer, booking, Auth, or token rows as release evidence.
4. Continue only after the owner accepts the postflight evidence for that step.

On a preflight or transactional failure, stop immediately. Confirm that the
failed migration has no ledger row and that transactional catalog/privilege
changes rolled back. Preserve the error, do not mark it applied, and do not
continue until the cause is understood. If the exact reviewed migration is
valid and only a prerequisite or transient issue was corrected, repeat its
dry-run and apply after approval. If the migration SQL itself needs correction
and that version has never committed in any environment, prepare a reviewed
package revision, record the new hash, and repeat the dry-run gate. If that
version committed anywhere, preserve it and use a separately reviewed forward
correction; never rewrite an applied migration.

If one or more migrations committed before a later failure, do not attempt
down-migrations or delete ledger rows. Preserve the committed versions, stop
application writes if needed under the change approval, and choose a forward
fix or an approved restore to an isolated environment. A production restore,
history repair, or manual SQL remediation requires separate explicit approval.

## Local rehearsal and limits

The isolated harness tests the correction against an inventory-shaped
predecessor, including a failed dependent-view preflight and rollback
assertions. It also applies Business Type, Admin, Trainer MVP, and series
listing in order on a synthetic Phase 2B baseline, then exercises SQL/RLS,
concurrency, and Trainer API behavior. The inventory is not executable SQL and
cannot reproduce every hosted object or prove target identity.

The Supabase CLI was run from a pinned, checksum-verified binary; it was not
installed system-wide.
## Pinned CLI validation evidence

The official Supabase CLI `v3.1.0` release was downloaded from
[supabase/cli GitHub releases](https://github.com/supabase/cli/releases/tag/v3.1.0)
and verified against that release's `checksums.txt`. SHA-256 values:

| Platform archive | SHA-256 | Use |
|---|---|---|
| `supabase_3.1.0_linux_amd64.tar.gz` | `dbe9fd66771337fc198727da86b9d3551302f87a7091cd8781be2a4cd0c8ac4d` | Binary executed for CLI database tests. |
| `supabase_3.1.0_windows_amd64.zip` | `4881f8ee3019d159c7c5f276f90a14918dd8846b796f8c71e0dd8ff7efbe2267` | Windows archive checksum verified; extracted binary reported version `3.1.0`. |

The Linux binary ran inside disposable `postgres:17.6-bookworm` with Docker
`NetworkMode=none`, no published ports, and an ephemeral writable container
layer. The only database URL used was loopback within that same container;
there were no hosted credentials or production connections.

Validation results:

- Actual generated five-migration package, against a database with no history:
  `db push --dry-run` selected exactly the ordered five forward files listed
  above. It created no `schema_migrations` table. Neither September version was
  present in the package or selected by the CLI.
- CLI behavior was then exercised with disposable, harmless SQL probes carrying
  the same five forward version prefixes. The initial dry-run selected only
  stage 1 and made no history changes. The first push created
  `supabase_migrations.schema_migrations` and recorded only the migration it
  actually ran. Repeating that stage reported the database up to date and left
  the ledger unchanged.
- Each cumulative stage's dry-run selected exactly its next migration. The
  resulting ledger and a separate ordered execution log contained precisely
  the five forward versions in order; no `202609*` row was present.
- A deliberately failing transactional probe left the prior successful version
  recorded, created no version row for the failed migration, and rolled back
  its DDL. After inspecting and correcting the disposable probe, a dry-run
  selected only that missing version; retry applied it and preserved the
  consistent ledger/order.

The probe SQL was intentionally not the application migration body.
Subsequently, CLI v3.1.0 applied all five hash-pinned **actual** migration
bodies in cumulative stages to a disposable PostgreSQL 17.6 container with
networking disabled. Its synthetic Phase 2B baseline was adjusted to reproduce
the observed nine-column catalog predecessor and ACL; it is not a restored
hosted schema. Each stage's dry run selected only that stage's new migration,
and the ledger contained exactly the five forward versions in order, without
the September versions. A dependent-view failure of the actual correction
rolled back without recording a version; removing the synthetic dependency
allowed a successful retry. A repeat push reported the database up to date and
left the ledger unchanged. Correction, Business Type, Admin, and Trainer SQL
assertions also passed after their corresponding stages.

The CLI execution and its SQL assertions do not establish hosted schema
compatibility. The first authorized staging push must still verify the real
target, exact pending list, and postflight state before production approval.
