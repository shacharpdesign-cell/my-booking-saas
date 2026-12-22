[CmdletBinding()]
param(
  [string]$LocalBackupDirectory = (Join-Path $env:TEMP 'mybooking-staging-backups'),
  [int]$RetentionDays = 35,
  [int]$RetentionWeeks = 12,
  [int]$RetentionMonths = 12,
  [switch]$DryRun,
  [switch]$SkipStorageObjects,
  [switch]$AllowPublicNetwork
)

$ErrorActionPreference = 'Stop'

function Require-Env([string]$Name) {
  $value = [Environment]::GetEnvironmentVariable($Name)
  if ([string]::IsNullOrWhiteSpace($value)) { throw "Missing secure local setting: $Name" }
  return $value
}

function Write-JsonLog([string]$LogPath, [hashtable]$Record) {
  New-Item -ItemType Directory -Force -Path (Split-Path $LogPath) | Out-Null
  ($Record | ConvertTo-Json -Compress -Depth 8) | Add-Content -LiteralPath $LogPath -Encoding UTF8
}

function ConvertFrom-Secure([System.Security.SecureString]$Secure) {
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
  try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

function Protect-AesFile([string]$InputFile, [string]$OutputFile, [byte[]]$KeyBytes) {
  $salt = [Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
  $iv = [Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
  $derive = [Security.Cryptography.Rfc2898DeriveBytes]::new($KeyBytes, $salt, 100000, [Security.Cryptography.HashAlgorithmName]::SHA256)
  $key = $derive.GetBytes(32)
  $aes = [Security.Cryptography.Aes]::Create()
  $aes.KeySize = 256
  $aes.Key = $key
  $aes.IV = $iv
  $aes.Mode = [Security.Cryptography.CipherMode]::CBC
  $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
  $inputStream = [IO.File]::OpenRead($InputFile)
  $outputStream = [IO.File]::Create($OutputFile)
  try {
    $outputStream.Write([byte[]](1,0,0,0),0,4)
    $outputStream.Write([byte[]]$salt,0,$salt.Length)
    $outputStream.Write([byte[]]$iv,0,$iv.Length)
    $encryptor = $aes.CreateEncryptor()
    $cryptoStream = [Security.Cryptography.CryptoStream]::new($outputStream,$encryptor,[Security.Cryptography.CryptoStreamMode]::Write)
    try { $inputStream.CopyTo($cryptoStream); $cryptoStream.FlushFinalBlock() }
    finally { $cryptoStream.Dispose(); $encryptor.Dispose() }
  } finally { $inputStream.Dispose(); $outputStream.Dispose(); $aes.Dispose(); $derive.Dispose() }
}

function Invoke-PgDump([string]$ConnectionString, [string]$CaBase64, [string]$RunDirectory, [string]$PlainDump) {
  $containerName = 'mybooking-staging-pgdump-' + [guid]::NewGuid().ToString('N').Substring(0,10)
  $caBytes = [Convert]::FromBase64String($CaBase64)
  [IO.File]::WriteAllBytes((Join-Path $RunDirectory 'ca.crt'),$caBytes)
  try {
    docker run --rm --network bridge -v "${RunDirectory}:/backup" `
      -e "PGDATABASEURL=$ConnectionString" -e "PGSSLROOTCERT=/backup/ca.crt" -e "PGSSLMODE=verify-full" `
      postgres:17.6-bookworm sh -lc "pg_dump --dbname=\"`$PGDATABASEURL\" --format=custom --no-owner --no-acl --compress=9 --file=/backup/staging-database.dump; pg_dumpall --globals-only --no-role-passwords --file=/backup/staging-globals.sql"
    if ($LASTEXITCODE -ne 0) { throw 'Staging PostgreSQL export failed.' }
  } finally {
    docker rm -f $containerName 2>$null | Out-Null
  }
}

$logDirectory = Join-Path $LocalBackupDirectory 'logs'
$logPath = Join-Path $logDirectory 'staging-backup.jsonl'
$started = (Get-Date).ToUniversalTime().ToString('o')

try {
  $configPath = Join-Path $env:LOCALAPPDATA 'MyBooking\backup\staging-backup.xml'
  if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { throw 'Secure Staging backup configuration is missing. Run configure-staging-backup.ps1.' }
  $config = Import-Clixml -LiteralPath $configPath
  $stagingUrl = [string]$config.StagingSupabaseUrl
  $databaseUrl = ConvertFrom-Secure ([System.Security.SecureString]$config.StagingDatabaseUrl)
  $serviceKey = ConvertFrom-Secure ([System.Security.SecureString]$config.StagingServiceRoleKey)
  $encryptionKeyB64 = ConvertFrom-Secure ([System.Security.SecureString]$config.BackupEncryptionKeyB64)
  $databaseCaB64 = ConvertFrom-Secure ([System.Security.SecureString]$config.StagingDatabaseCaB64)

  $uri = [Uri]$stagingUrl
  if ($uri.Scheme -ne 'https' -or $uri.Host -notmatch '\.supabase\.co$') { throw 'STAGING_SUPABASE_URL failed HTTPS validation.' }
  if ([string]::IsNullOrWhiteSpace($databaseUrl) -or $databaseUrl -notmatch '^postgresql://') { throw 'STAGING_BOOKING_DATABASE_URL failed validation.' }
  $keyBytes = [Convert]::FromBase64String($encryptionKeyB64)
  if ($keyBytes.Length -lt 32) { throw 'INDEPENDENT_BACKUP_ENCRYPTION_KEY_B64 must decode to at least 32 bytes.' }

  New-Item -ItemType Directory -Force -Path $LocalBackupDirectory | Out-Null
  $timestamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
  $runDirectory = Join-Path $LocalBackupDirectory $timestamp
  New-Item -ItemType Directory -Force -Path $runDirectory | Out-Null

  $plainDump = Join-Path $runDirectory 'staging-database.dump'
  $encryptedDump = Join-Path $runDirectory 'staging-database.dump.enc'
  $encryptedGlobals = Join-Path $runDirectory 'staging-globals.sql.enc'
  $manifest = Join-Path $runDirectory 'manifest.json'

  if ($DryRun) {
    Write-JsonLog $logPath @{ timestamp=$started; status='dry-run'; database='staging'; writes='none'; result='configuration-present' }
    [pscustomobject]@{ status='DRY_RUN_PASS'; timestamp=$timestamp; runDirectory=$runDirectory } | ConvertTo-Json -Compress
    return
  }

  if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Docker is required for isolated PostgreSQL backup tooling.' }
  if (-not $AllowPublicNetwork) { throw 'Explicit -AllowPublicNetwork is required for the read-only Staging database export.' }

  Invoke-PgDump $databaseUrl $databaseCaB64 $runDirectory $plainDump

  $plainHash = (Get-FileHash -LiteralPath $plainDump -Algorithm SHA256).Hash
  Protect-AesFile $plainDump $encryptedDump $keyBytes
  $globalsPlain = Join-Path $runDirectory 'staging-globals.sql'
  if (Test-Path -LiteralPath $globalsPlain -PathType Leaf) {
    Protect-AesFile $globalsPlain $encryptedGlobals $keyBytes
    Remove-Item -LiteralPath $globalsPlain -Force
  }
  Remove-Item -LiteralPath $plainDump -Force
  Remove-Item -LiteralPath (Join-Path $runDirectory 'ca.crt') -Force

  $encryptedHash = (Get-FileHash -LiteralPath $encryptedDump -Algorithm SHA256).Hash
  $globalsName = if (Test-Path -LiteralPath $encryptedGlobals -PathType Leaf) { 'staging-globals.sql.enc' } else { $null }
  [ordered]@{
    environment='staging'
    projectUrlFingerprint=(Get-FileHash -InputStream ([IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($stagingUrl))) -Algorithm SHA256).Hash
    timestamp=$timestamp
    databaseBackup='staging-database.dump.enc'
    globalsBackup=$globalsName
    plainSha256BeforeEncryption=$plainHash
    encryptedSha256=$encryptedHash
    roles='included by pg_dump role/database dump scope'
    rls='included'
    functions='included'
    auth='auth schema included where role access permits; Auth identity/config recovery inventory requires provider export approval'
    storageObjects='pending separate object inventory/export'
  } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifest -Encoding UTF8

  $cutoff = (Get-Date).AddDays(-$RetentionDays)
  Get-ChildItem -LiteralPath $LocalBackupDirectory -Directory |
    Where-Object { $_.Name -match '^\d{8}T\d{6}Z$' -and $_.CreationTimeUtc -lt $cutoff } |
    Remove-Item -Recurse -Force

  Write-JsonLog $logPath @{ timestamp=$started; status='success'; database='staging'; encryptedSha256=$encryptedHash; hostedWrites='none' }
  [pscustomobject]@{ status='PASS'; timestamp=$timestamp; encryptedSha256=$encryptedHash; runDirectory=$runDirectory } | ConvertTo-Json -Compress
} catch {
  $errorText = $_.Exception.Message
  Write-JsonLog $logPath @{ timestamp=$started; status='failure'; error=$errorText }
  throw
}
