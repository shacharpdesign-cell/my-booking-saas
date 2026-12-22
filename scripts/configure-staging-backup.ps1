[CmdletBinding()]
param([switch]$NoPrompt)

$ErrorActionPreference = 'Stop'
$configDirectory = Join-Path $env:LOCALAPPDATA 'MyBooking\backup'
$configPath = Join-Path $configDirectory 'staging-backup.xml'
New-Item -ItemType Directory -Force -Path $configDirectory | Out-Null

$databaseUrl = Read-Host 'Staging direct PostgreSQL URL (postgresql://)' -AsSecureString
$serviceKey = Read-Host 'Staging service-role key (server-only)' -AsSecureString
$backupKey = Read-Host 'Independent backup AES key (base64, 32 bytes minimum)' -AsSecureString
$databaseCa = Read-Host 'Staging database CA certificate (base64)' -AsSecureString
$config = [ordered]@{
  StagingSupabaseUrl = Read-Host 'Staging Supabase HTTPS URL (https://<ref>.supabase.co)'
  StagingDatabaseUrl = $databaseUrl
  StagingServiceRoleKey = $serviceKey
  BackupEncryptionKeyB64 = $backupKey
  StagingDatabaseCaB64 = $databaseCa
  IndependentBackupDirectory = Read-Host 'Independent backup destination directory'
  IndependentStorageDirectory = Read-Host 'Independent Storage backup destination directory'
}

if ($config.StagingSupabaseUrl -notmatch '^https://[a-z0-9]{20}\.supabase\.co/?$') { throw 'Staging Supabase URL is not an exact HTTPS project URL.' }
if (-not (Test-Path -LiteralPath $config.IndependentBackupDirectory)) { New-Item -ItemType Directory -Force -Path $config.IndependentBackupDirectory | Out-Null }
if (-not (Test-Path -LiteralPath $config.IndependentStorageDirectory)) { New-Item -ItemType Directory -Force -Path $config.IndependentStorageDirectory | Out-Null }

$config | Export-Clixml -LiteralPath $configPath
icacls $configPath /inheritance:r /grant:r "$env:USERDOMAIN\$env:USERNAME:(R,W)" | Out-Null
[pscustomobject]@{ status='PASS'; configPath=$configPath } | ConvertTo-Json -Compress
