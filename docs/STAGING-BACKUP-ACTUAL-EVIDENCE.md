# Staging Independent Backup Actual Evidence

## Status

- First Staging database backup: completed
- Host: authorized `booking-staging` pg_service entry
- Hosted writes: none
- Migration changes: none
- Pilot activation: unchanged
- Encryption: age X25519, ChaCha20-Poly1305
- Backup location: `C:\secure-release\staging-independent-backups\20261222T135949Z`
- Independent off-site copy: not created; no destination or Storage credentials configured
- Recovery identity: `C:\secure-release\staging-backup-key-escrow-20261222\staging-backup-recovery.key`

## Restore Evidence

- Restored in a network-isolated PostgreSQL 17.6 Docker container
- Core application tables restored: `profiles`, `appointments`, `customers`, `services`
- RLS-enabled public relations verified: 24
- Staging row counts in the disposable restore: 0 profiles, 0 appointments, 0 customers
- Supabase-only `supabase_vault` extension is unavailable in plain PostgreSQL 17.6
- This is partial PostgreSQL restoration, not verified full Supabase disaster recovery
- Full ownership and ACL recovery requires restoring against a Supabase-compatible role map, preserving `anon`, `authenticated`, `authenticator`, `service_role`, `booking_api`, `booking_executor`, `postgres` and `supabase_admin`; plain PostgreSQL cannot prove that grant graph
- Auth recovery requires a separately approved Auth export/configuration recovery procedure
- Container and plaintext restore files were removed

## Scheduler

- `MyBooking Staging Independent Backup`: registered, daily 02:30, local computer required
- `MyBooking Staging Independent Backup Monitor`: registered, daily 03:15
- Docker-dependent task removed
- Native task `MyBooking Staging Native Backup` registered and triggered
- Native task result: `1`; JSONL exact blocker: `Native PostgreSQL client tools missing: pg_dump.exe and pg_dumpall.exe are required.`
- Manual authenticated backup execution succeeded
- A verified daily run requires an approved Windows logon/session or a separate cloud runner with direct PostgreSQL tooling
- Monitor manual execution succeeded

## Remaining Independent Destination

No independent destination or Storage credential was found. Configure one approved destination before off-site copy verification.
