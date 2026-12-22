# MyBooking Final Staging Release Readiness

## Release State

- Private source checkpoint: `b7041604169719a38f0ff5aeb644481c122937e9`
- Staging project ref: `xcydfltaqgqlfwmhdssd`
- Direct PostgreSQL connectivity: verified read-only
- PostgreSQL: 17.11
- Public relations: 25
- RLS-enabled public tables: 24
- Staging migration history: 3 applied migrations
- Applied: `20261215000000`, `20261215000001`, `20261216000000`
- Hosted migration writes: none
- Hosted data changes: none
- Pilot writes: disabled
- Meta/SMS/Morning external processing: disabled
- External Web Push delivery: disabled

## Migration Reconciliation

The 17-migration manifest is reconciled locally. The following 14 migrations are pending against actual Staging history:

`20261218000000`, `20261219000000`, `20261221000000`, `20261222000000`, `20261223000000`, `20261225000000`, `20261226000000`, `20261226010000`, `20261226020000`, `20261226030000`, `20261226040000`, `20261227000000`, `20261227010000`, `20261228000000`.

The local package is at `build/staging-release-readiness`. It contains only migration files and a manifest; it does not apply migrations or contact hosted services.

Build or verify it locally:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\create-staging-release-package.ps1
```

## Read-Only Staging Evidence

- Exact ref `xcydfltaqgqlfwmhdssd` confirmed in `pg_service.conf`.
- Read-only direct PostgreSQL connection succeeded with current role `postgres` and project database `postgres`.
- Supabase migration history table was reached.
- Anonymous `profiles` REST read returned 0 rows.
- Supabase Auth settings returned email autoconfirm disabled.
- Existing `STAGING_APP_ORIGIN` is not an approved HTTPS origin, so the existing read-only owner/admin script cannot complete.
- Native `pg_dump` is unavailable locally; native PostgreSQL installer was canceled by the operator/user at 0x800704c7.
- Native `age` 1.4.0 is installed and scheduled-task failure handling was validated; no native `pg_dump` archive can be created until the PostgreSQL client is installed.

## Scheduled Backup

- Manual authenticated Staging backup succeeded before this phase.
- The Docker-dependent task was removed and replaced by `MyBooking Staging Native Backup`.
- Native scheduled run was triggered and failed with task result `1`; JSONL recorded `Native PostgreSQL client tools missing: pg_dump.exe and pg_dumpall.exe are required.`
- Latest scheduled result codes: `267014` / `2147946720`.
- The scheduled task remains registered but is not verified.
- Required supported fix: native PostgreSQL 17 client tools or a separate always-on approved runner.
- Local recovery key and database archives remain outside Git under `C:\secure-release`.
- Independent off-site destination and Storage credentials are not configured.

## Isolated Migration Validation

- Customer push migration passed a network-isolated PostgreSQL 17.6 acceptance container with role/tenant assertions.
- Static Staging migration contract validation passed.
- The synthetic full-sequence attempt was not a valid application baseline because it omitted the three migrations already applied in Staging; it stopped at `20261218000000` with `public.profiles` missing.
- The exact sanitized baseline hash differs from the reviewed hash, so the existing transformation refused to execute. This is a release blocker: use the separately approved current baseline export or a new reviewed baseline hash.
- Full Supabase-compatible role, extension and ownership restoration requires an approved isolated Supabase project, not plain Docker PostgreSQL.
- Supabase-compatible role and extension evidence is still required from an approved isolated Supabase project, not a plain Docker PostgreSQL substitute.

## Customer Push Click-Through

- 21 focused Web Push policy tests passed.
- Notification payload URLs use only `/manage?push=<opaque-subscription-id>`.
- No raw management token or hash is included in notification payloads.
- Closed browser click requires an HttpOnly token-hash binding and validates subscription ownership.
- Appointment, fitness and waitlist targets remain tenant-separated.
- No external push delivery was performed.

Physical Android and iPhone tests remain required. Use [docs/CUSTOMER-WEB-PUSH-ACCEPTANCE.md](CUSTOMER-WEB-PUSH-ACCEPTANCE.md).

## Executable Staging Procedure

1. Approve exact Staging project and app origin.
2. Supply a staging-only HTTPS app origin.
3. Set Staging pilot maintenance and external delivery gates to disabled.
4. Restore or reconstruct the exact applied migration baseline in an isolated Supabase Staging project.
5. Reconcile actual migration-history rows with the manifest.
6. Apply only unapplied migrations in numeric order, one transaction at a time.
7. Run RLS, role, notification, waitlist, Wellness, Morning and customer-push smoke checks.
8. Run physical Android/iPhone push acceptance before enabling external delivery.

No hosted command is included in this package. All hosted operations require separate approval.

## Rollback

- Preserve the previous migration history and schema snapshot.
- Do not run destructive migrations or reset Staging.
- If migration one fails, stop and leave the transaction rolled back.
- Roll back application deployment separately to the previous Vercel deployment.
- If external delivery was accidentally enabled, disable it and pilot maintenance immediately.
- Restore only into an isolated Staging project; never restore over Production.

## Authenticated Test Identities

The existing secure-release env file does not contain the owner/admin JWT variables required by `verify-staging-readonly.ps1`:

- `STAGING_OWNER_A_JWT`
- `STAGING_OWNER_A_ID`
- `STAGING_OWNER_A_SLUG`
- `STAGING_OWNER_B_JWT`
- `STAGING_OWNER_B_ID`
- `STAGING_OWNER_B_SLUG`
- `STAGING_ADMIN_JWT`
- `STAGING_ADMIN_ID`

Create these through the approved secret manager and disposable staging fixtures only. Never put JWTs in source or chat.

## Remaining Approval Requirements

- Approved HTTPS Staging app origin
- Approved complete migration application
- Approved isolated Supabase-compatible restore baseline
- Native PostgreSQL client installation or approved cloud scheduled runner
- Independent off-site database/Storage destination
- Independent encrypted recovery-key escrow
- Staging owner/admin/JWT fixture identities
- Physical Android and iPhone notification acceptance
- Approval for Vercel Staging deployment
- Approval to enable external Web Push only after all gates pass
