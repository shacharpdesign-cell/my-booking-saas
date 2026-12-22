[CmdletBinding()]
param(
  [string]$SecureDirectory='C:\secure-release',
  [string]$BackupDirectory='C:\secure-release\staging-independent-backups-native',
  [int]$RetentionDays=35
)

$ErrorActionPreference='Stop'
$started=(Get-Date).ToUniversalTime().ToString('o')
New-Item -ItemType Directory -Force -Path $BackupDirectory|Out-Null
$statusLog=Join-Path $BackupDirectory 'native-backup-status.jsonl'

function Write-Status([hashtable]$Record){($Record|ConvertTo-Json -Compress)|Add-Content -LiteralPath $statusLog -Encoding UTF8}

try{
  $nativeBin='C:\Users\shach\.copilot\tools\postgresql-17.6-1-windows-x64\pgsql\bin'
  $pgDump=Get-Command (Join-Path $nativeBin 'pg_dump.exe') -ErrorAction SilentlyContinue
  $pgDumpAll=Get-Command (Join-Path $nativeBin 'pg_dumpall.exe') -ErrorAction SilentlyContinue
  $age=Get-Command age.exe -ErrorAction SilentlyContinue
  if(-not $pgDump-or -not $pgDumpAll){throw 'Native PostgreSQL client tools missing: pg_dump.exe and pg_dumpall.exe are required.'}
  if(-not $age){throw 'Native age encryption CLI missing: age.exe is required.'}

  $service=Join-Path $SecureDirectory 'pg_service.conf'
  $pgpass=Join-Path $SecureDirectory 'pgpass'
  $ca=Join-Path $SecureDirectory 'staging-db-ca.pem'
  $keyDir=Join-Path $SecureDirectory 'staging-backup-key-escrow-20261222'
  foreach($file in @($service,$pgpass,$ca,(Join-Path $keyDir 'staging-backup-recovery.key'),(Join-Path $keyDir 'staging-backup-recipient.txt'))){
    if(-not (Test-Path -LiteralPath $file -PathType Leaf)){throw "Missing secure Staging backup input: $file"}
  }

  $timestamp=(Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
  $runDirectory=Join-Path $BackupDirectory $timestamp
  New-Item -ItemType Directory -Force -Path $runDirectory|Out-Null

  $oldService=$env:PGSERVICEFILE;$oldPass=$env:PGPASSFILE;$oldCa=$env:PGSSLROOTCERT;$oldMode=$env:PGSSLMODE;$oldTimeout=$env:PGCONNECT_TIMEOUT
  try{
    $env:PGSERVICEFILE=$service;$env:PGSERVICE='booking-staging';$env:PGPASSFILE=$pgpass;$env:PGSSLROOTCERT=$ca;$env:PGSSLMODE='require';$env:PGCONNECT_TIMEOUT='15'
    $databaseOutput='--file='+(Join-Path $runDirectory 'staging-database.dump')
    & $pgDump.Source '--dbname=service=booking-staging' '--format=custom' '--no-owner' '--no-acl' '--compress=9' $databaseOutput
    if($LASTEXITCODE-ne 0){throw 'Native pg_dump failed.'}
    $globalsOutput='--file='+(Join-Path $runDirectory 'staging-globals.sql')
    & $pgDumpAll.Source '--globals-only' '--no-role-passwords' $globalsOutput
    if($LASTEXITCODE-ne 0){throw 'Native pg_dumpall failed.'}
  }finally{
    $env:PGSERVICEFILE=$oldService;$env:PGSERVICE=$null;$env:PGPASSFILE=$oldPass;$env:PGSSLROOTCERT=$oldCa;$env:PGSSLMODE=$oldMode;$env:PGCONNECT_TIMEOUT=$oldTimeout
  }

  $databasePlain=Join-Path $runDirectory 'staging-database.dump'
  $globalsPlain=Join-Path $runDirectory 'staging-globals.sql'
  $databaseHash=(Get-FileHash -LiteralPath $databasePlain -Algorithm SHA256).Hash
  $globalsHash=(Get-FileHash -LiteralPath $globalsPlain -Algorithm SHA256).Hash
  $recipient=(Get-Content -LiteralPath (Join-Path $keyDir 'staging-backup-recipient.txt') -Raw).Trim()
  & $age.Source '-r' $recipient '-o' (Join-Path $runDirectory 'staging-database.dump.age') $databasePlain
  if($LASTEXITCODE-ne 0){throw 'Native age database encryption failed.'}
  & $age.Source '-r' $recipient '-o' (Join-Path $runDirectory 'staging-globals.sql.age') $globalsPlain
  if($LASTEXITCODE-ne 0){throw 'Native age globals encryption failed.'}
  Remove-Item -LiteralPath $databasePlain,$globalsPlain -Force

  $databaseEncrypted=Join-Path $runDirectory 'staging-database.dump.age'
  $globalsEncrypted=Join-Path $runDirectory 'staging-globals.sql.age'
  $manifest=[ordered]@{
    timestamp=(Get-Date).ToUniversalTime().ToString('o')
    environment='staging'
    exportMethod='native-pg_dump-pg_dumpall-plus-age'
    writesPerformed=$false
    plainDatabaseSha256=$databaseHash
    plainGlobalsSha256=$globalsHash
    databaseSha256=(Get-FileHash -LiteralPath $databaseEncrypted -Algorithm SHA256).Hash
    globalsSha256=(Get-FileHash -LiteralPath $globalsEncrypted -Algorithm SHA256).Hash
    independentOffsiteCopy=$false
  }
  $manifest|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $runDirectory 'manifest.json') -Encoding UTF8

  $cutoff=(Get-Date).AddDays(-$RetentionDays)
  Get-ChildItem -LiteralPath $BackupDirectory -Directory|Where-Object{$_.Name-match '^\d{8}T\d{6}Z$'-and $_.CreationTimeUtc-lt $cutoff}|Remove-Item -Recurse -Force
  Write-Status @{timestamp=$started;status='success';run=$runDirectory;writesPerformed=$false;independentOffsiteCopy=$false}
  [pscustomobject]@{status='PASS';run=$runDirectory}|ConvertTo-Json -Compress
}catch{
  Write-Status @{timestamp=$started;status='failure';error=$_.Exception.Message}
  throw
}
