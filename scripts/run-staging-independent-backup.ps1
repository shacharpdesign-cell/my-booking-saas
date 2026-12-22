[CmdletBinding()]
param(
  [string]$SecureDirectory = 'C:\secure-release',
  [string]$BackupDirectory = 'C:\secure-release\staging-independent-backups',
  [int]$RetentionDays = 35
)

$ErrorActionPreference='Stop'
$serviceFile=Join-Path $SecureDirectory 'pg_service.conf'
$passFile=Join-Path $SecureDirectory 'pgpass'
$caFile=Join-Path $SecureDirectory 'staging-db-ca.pem'
$keyDirectory=Join-Path $SecureDirectory 'staging-backup-key-escrow-20261222'
foreach($file in @($serviceFile,$passFile,$caFile)){if(-not (Test-Path -LiteralPath $file -PathType Leaf)){throw "Missing authorized Staging configuration: $file"}}
if(-not (Test-Path -LiteralPath (Join-Path $keyDirectory 'staging-backup-recovery.key') -PathType Leaf)){throw 'Missing age recovery identity.'}

$timestamp=(Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$runDirectory=Join-Path $BackupDirectory $timestamp
New-Item -ItemType Directory -Force -Path $runDirectory|Out-Null
$statusLog=Join-Path $BackupDirectory 'staging-independent-backup.jsonl'
$started=(Get-Date).ToUniversalTime().ToString('o')

try{
  $dockerDesktop='C:\Program Files\Docker\Docker\Docker Desktop.exe'
  if((Get-Command docker -ErrorAction SilentlyContinue)-and (Test-Path -LiteralPath $dockerDesktop)){docker desktop start 2>$null|Out-Null}

  $dockerReady=$false
  for($attempt=0;$attempt-lt60;$attempt++){
    docker info --format '{{.ServerVersion}}' 2>$null|Out-Null
    if($LASTEXITCODE-eq 0){$dockerReady=$true;break}
  }
  if(-not $dockerReady){throw 'Docker Desktop/Linux engine did not become ready.'}

  docker run --rm --network bridge `
    -v "${SecureDirectory}:/secure:ro" -v "${runDirectory}:/backup" `
    postgres:17.6-bookworm sh -lc 'cp /secure/pg_service.conf /tmp/pg_service.conf; cp /secure/pgpass /tmp/pgpass; cp /secure/staging-db-ca.pem /tmp/staging-db-ca.pem; chmod 600 /tmp/pgpass /tmp/staging-db-ca.pem; PGSERVICEFILE=/tmp/pg_service.conf PGSERVICE=booking-staging PGPASSFILE=/tmp/pgpass PGSSLROOTCERT=/tmp/staging-db-ca.pem PGSSLMODE=verify-full pg_dump --dbname="service=booking-staging" --format=custom --no-owner --no-acl --compress=9 --file=/backup/staging-database.dump; PGSERVICEFILE=/tmp/pg_service.conf PGSERVICE=booking-staging PGPASSFILE=/tmp/pgpass PGSSLROOTCERT=/tmp/staging-db-ca.pem PGSSLMODE=verify-full pg_dumpall --globals-only --no-role-passwords --file=/backup/staging-globals.sql'
  if($LASTEXITCODE-ne 0){throw 'Staging database export failed.'}

  $databasePlain=Join-Path $runDirectory 'staging-database.dump'
  $globalsPlain=Join-Path $runDirectory 'staging-globals.sql'
  $databaseHash=(Get-FileHash -LiteralPath $databasePlain -Algorithm SHA256).Hash
  $globalsHash=(Get-FileHash -LiteralPath $globalsPlain -Algorithm SHA256).Hash

  docker run --rm `
    -v "${keyDirectory}:/keys:ro" -v "${runDirectory}:/backup" `
    alpine:3.20 sh -lc 'apk add --no-cache age >/dev/null 2>&1; recipient=$(cat /keys/staging-backup-recipient.txt); age -r "$recipient" -o /backup/staging-database.dump.age /backup/staging-database.dump; age -r "$recipient" -o /backup/staging-globals.sql.age /backup/staging-globals.sql'
  if($LASTEXITCODE-ne 0){throw 'Authenticated age encryption failed.'}

  Remove-Item -LiteralPath $databasePlain,$globalsPlain -Force
  $databaseEncrypted=Join-Path $runDirectory 'staging-database.dump.age'
  $globalsEncrypted=Join-Path $runDirectory 'staging-globals.sql.age'
  $manifest=[ordered]@{
    timestamp=(Get-Date).ToUniversalTime().ToString('o')
    environment='staging'
    host='authorized-pg-service:booking-staging'
    writesPerformed=$false
    encryption='age-X25519-ChaCha20-Poly1305'
    plainDatabaseSha256=$databaseHash
    plainGlobalsSha256=$globalsHash
    databaseSha256=(Get-FileHash -LiteralPath $databaseEncrypted -Algorithm SHA256).Hash
    globalsSha256=(Get-FileHash -LiteralPath $globalsEncrypted -Algorithm SHA256).Hash
    independentOffsiteCopy=$false
  }
  $manifest|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $runDirectory 'manifest.json') -Encoding UTF8

  $cutoff=(Get-Date).AddDays(-$RetentionDays)
  Get-ChildItem -LiteralPath $BackupDirectory -Directory|
    Where-Object {$_.Name-match '^\d{8}T\d{6}Z$'-and $_.CreationTimeUtc-lt $cutoff}|
    Remove-Item -Recurse -Force

  $record=@{timestamp=$started;status='success';run=$runDirectory;writesPerformed=$false;independentOffsiteCopy=$false}
  ($record|ConvertTo-Json -Compress)|Add-Content -LiteralPath $statusLog -Encoding UTF8
  $record|ConvertTo-Json -Compress
}catch{
  Remove-Item -LiteralPath $runDirectory -Recurse -Force -ErrorAction SilentlyContinue
  $record=@{timestamp=$started;status='failure';error=$_.Exception.Message}
  ($record|ConvertTo-Json -Compress)|Add-Content -LiteralPath $statusLog -Encoding UTF8
  throw
}
