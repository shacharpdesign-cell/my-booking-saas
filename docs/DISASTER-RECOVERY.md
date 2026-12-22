# MyBooking Backup and Disaster Recovery

## Status

This document separates locally implemented controls from approvals required for hosted services. No hosted Supabase settings, migrations, credentials, Vercel production aliases or external notifications are changed here.

## Recovery Targets

- **Source RTO:** 1 hour for a clean checkpoint restore.
- **Source RPO:** 24 hours for scheduled source backups; versioned pre-deployment and pre-migration checkpoints reduce this to the last approved checkpoint.
- **Database RTO:** 4 hours for the first restore exercise; 2 hours is the pre-pilot target after provider tooling is approved.
- **Database RPO:** 24 hours for daily backups. A lower RPO requires Supabase PITR or a separate approved continuous replication service.
- **Storage RTO:** 4 hours for metadata and 8 hours for large objects, depending on provider export limits.
- **Storage RPO:** 24 hours for database-linked object metadata and weekly independent object copies; daily object copies are recommended before customer uploads become active.

## Source Code

The authorized private repository is `shacharpdesign-cell/my-booking-saas-backup`. The public original repository is never a backup destination.

Required controls:

1. GitHub API must report `private: true` before every push.
2. A credential or missing repository API response fails closed.
3. Backup branches are named `checkpoint/<UTC timestamp>-<SHA>` or `release/<UTC timestamp>-<SHA>`.
4. Release checkpoints are created before deployment and migration work.
5. GitHub Actions only pushes to the private backup repository. It does not push source `main` and does not call Vercel.
6. Excluded: `.env*` except reviewed examples, credentials, node_modules, `.next`, test results, screenshots, ZIP/log artifacts and disposable harness output.

Scripts:

- `scripts/verify-private-backup.ps1`
- `scripts/create-release-checkpoint.ps1`
- `scripts/backup-monitor.ps1`
- `.github/workflows/private-backup.yml`

## Supabase Database and Storage

The hosted Supabase plan and current backup capabilities must be inspected read-only. No plan purchase or setting change is made locally.

Minimum design:

- Daily encrypted logical or provider-native database backup.
- Weekly independent copy outside the primary Supabase project or region.
- 35 daily, 12 weekly and 12 monthly restore points where provider storage permits.
- Separate customer Storage object inventory and object copy outside Git.
- Include database schema, data, RLS policies, functions, triggers, auth-role configuration evidence and migration history.
- Authentication recovery is documented separately because password hashes and admin credentials must never enter Git.
- Future customer documents, images and uploaded assets must be included by bucket inventory and object lifecycle policy.

Storage cost formula:

```text
monthly database + object cost =
  (database compressed GB * provider database backup GB-month rate)
  + (independent copy GB * off-site storage GB-month rate)
  + (egress GB per restore * provider egress rate)
  + (daily object copy GB-churn * object storage GB-month rate)
```

Example planning estimate only, not a purchase:

- Database: 10 GB compressed
- Storage: 50 GB objects
- Daily churn: 2 GB database, 5 GB objects
- Independent copies: 35 daily + 12 weekly + 12 monthly

The exact cost is derived from the live Supabase plan and chosen off-site provider; the hosted plan must be inspected read-only before a contractual estimate.

## Restore Procedure

### GitHub

1. Confirm private repository visibility.
2. Fetch the expected checkpoint and verify SHA.
3. Clone into a clean worktree.
4. Install dependencies with `npm ci` and install the standalone dependencies if restoring that app.
5. Run lint, TypeScript and both builds.

### Supabase

1. Restore only into a newly created disposable or isolated Supabase project.
2. Restore schema and data from an encrypted provider-native or logical snapshot.
3. Restore RLS, functions and migration history.
4. Restore Auth configuration and service accounts from operator-held secrets without copying them to Git.
5. Restore Storage objects and validate object permissions by bucket.
6. Never restore over production without explicit approval.

### Vercel

1. Use the previous known-good deployment ID recorded in release evidence.
2. Reconnect environment variables from a secret inventory, not from Git.
3. Rebuild and verify Preview before promoting.
4. Preserve the previous alias deployment for rollback.
5. Do not promote a backup to production without approval.

### Third Parties

- Meta/WhatsApp: restore approved templates and credentials separately; external delivery remains disabled until reconnection approval.
- Morning: restore sandbox keys only, no production secret in Git, and keep live payment processing disabled until approval.
- Web Push: restore VAPID private key to server-only secret storage; external delivery remains disabled until approval.

## Disposable Restore Exercise

Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/restore-exercise.ps1
```

The script starts two network-isolated PostgreSQL 17.6 containers, applies synthetic acceptance migrations, exports a snapshot, restores it into the sink, validates RLS and record counts, runs Web Push tests and builds the application.

Pass criteria:

- Snapshot export and import exit 0.
- Push preferences, subscriptions and jobs restore.
- Owner subscription RLS policy exists.
- 16 focused Web Push tests pass with mocked delivery.
- Lint, TypeScript and production build pass.
- No hosted database or live service is contacted.

## Monitoring

Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/backup-monitor.ps1
```

Status is appended outside Git to `%TEMP%\mybooking-backup-monitor\backup-status.jsonl`.

Recommended alert channels:

- Failure: immediate owner notification.
- SHA mismatch: immediate security/backup escalation.
- Repository visibility change to public: immediate stop and escalation.
- Missed daily source or database backup: owner notification within 1 hour.
- Weekly restore test failure: within 1 business day.

## External Actions Requiring Approval

- Inspect and select the hosted Supabase backup/PITR plan.
- Configure Supabase scheduled backups and off-site independent copies.
- Create and fund approved off-site object storage.
- Install a scheduled database backup runner and secret access.
- Configure private GitHub Actions secret `PRIVATE_BACKUP_TOKEN`.
- Approve a one-time restore into an isolated hosted Supabase project.
- Purchase or change any service plan.
