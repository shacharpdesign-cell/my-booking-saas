# Staging Independent Backup Activation

## Current State

- Supabase hosted Staging is Free Plan and has no managed database backups.
- No Staging credentials or independent Storage destination are configured in this local process.
- Database and Storage export scripts are implemented but fail closed until secure local configuration exists.
- No hosted data, migrations or pilot gates are changed.

## Required Secure Local Setup

Run in an isolated PowerShell process opened by the authorized operator:

```powershell
Set-Location C:\Users\shach\my-booking-saas
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\configure-staging-backup.ps1
```

Enter, but never paste into chat or source:

- Staging Supabase URL: `https://<project-ref>.supabase.co`
- Direct Staging PostgreSQL URL: `postgresql://<role>:<password>@db.<ref>.supabase.co:5432/postgres?sslmode=verify-full`
- Staging service-role key
- Staging database CA certificate, base64 encoded
- Independent backup AES key, base64 encoded with at least 32 random bytes
- Independent database destination directory
- Independent Storage destination directory

Generate the encryption key locally:

```powershell
$bytes=New-Object byte[] 32
[Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
[Convert]::ToBase64String($bytes)
```

The key must be retained in an approved secret manager and on an independent recovery copy. Losing it makes encrypted backups unreadable.

Configuration is written under:

```text
%LOCALAPPDATA%\MyBooking\backup\staging-backup.xml
```

The file uses Windows DPAPI for SecureString fields and is ACL-restricted to the configuring Windows user. Do not copy it to Git or a shared folder.

## Independent Destination

Use a separate physical or cloud path not inside the source repository. Recommended minimum:

- Database directory on encrypted external disk or an encrypted S3-compatible bucket
- Storage objects directory on the same independent provider, separate prefix
- Versioning enabled
- Object lock or immutable retention enabled for critical generations
- No public access

The scripts currently support local independent directories. Cloud upload is a separate approved adapter and will not be activated without destination credentials.

## Daily Execution

Configure the Windows scheduled task:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\configure-staging-backup-task.ps1 -DailyTime '02:30'
```

Daily execution requires the local Windows computer to be online, the user to be able to run the task and network access to Staging and the independent destination. A scheduled task cannot run during shutdown, sleep or reboot. A cloud runner is required for execution independent of this computer.

## Manual Backup

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup-staging.ps1 -AllowPublicNetwork
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup-staging-storage.ps1 -AllowPublicNetwork
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\monitor-staging-backup.ps1
```

The database runner:

- Uses direct PostgreSQL TLS verification
- Exports custom-format database content
- Exports role/globals where the role has permission
- Includes public/application schema, data, RLS policies, functions and Auth schema data where access permits
- Encrypts database and globals exports locally with AES-256-CBC
- Deletes plaintext exports after encryption
- Does not execute hosted writes or migrations
- Logs success/failure outside Git

The Storage runner:

- Lists Storage buckets and objects through the Staging service-role key
- Downloads object contents
- Encrypts each object locally
- Writes a SHA-256 inventory manifest
- Does not modify objects or expose public URLs

## Retention

Initial local retention:

- 35 daily generations
- 12 weekly generations
- 12 monthly generations

The runner currently removes directory generations older than 35 days. Independent storage retention and weekly/monthly promotion must be configured in the provider or destination script. Do not use local-only retention as the only recovery copy.

## Integrity and Failure Alerts

The database runner writes JSONL success/failure records outside Git. The monitoring script checks that the latest backup is no older than 26 hours, writes status and alert JSONL records and attempts a Windows Application Event Log entry.

For alert delivery, configure an approved webhook or SMTP endpoint in a later secret-safe adapter. Do not place tokens in the repository or Task Scheduler command line.

## Isolated Restore Verification

After at least one successful backup:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify-staging-backup-restore.ps1
```

The verifier:

- Decrypts only a temporary restore copy
- Starts a network-isolated PostgreSQL 17.6 disposable container
- Restores the database dump
- Checks core application relations and RLS policy presence
- Removes the container and temporary plaintext dump

## Security Boundaries

- No credential values are written to chat or Git.
- No source backup triggers Staging write operations.
- No migration is applied.
- No pilot gate or external delivery setting is changed.
- Database and Storage exports remain outside the source repository.
