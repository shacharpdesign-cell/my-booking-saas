[CmdletBinding()]
param([string]$LatestRunDirectory)

$ErrorActionPreference='Stop'
$configPath=Join-Path $env:LOCALAPPDATA 'MyBooking\backup\staging-backup.xml'
if(-not (Test-Path -LiteralPath $configPath)){throw 'Secure Staging backup configuration is missing.'}
$config=Import-Clixml -LiteralPath $configPath
function ConvertFrom-Secure([System.Security.SecureString]$Secure){$ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure);try{return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}}
$keyBytes=[Convert]::FromBase64String((ConvertFrom-Secure ([System.Security.SecureString]$config.BackupEncryptionKeyB64)))

function Unprotect-AesFile([string]$InputFile,[string]$OutputFile,[byte[]]$KeyBytes){
  $input=[IO.File]::OpenRead($InputFile);$output=[IO.File]::Create($OutputFile)
  try{
    $magic=New-Object byte[] 4;$input.Read($magic,0,4)|Out-Null
    $salt=New-Object byte[] 16;$iv=New-Object byte[] 16;$input.Read($salt,0,16)|Out-Null;$input.Read($iv,0,16)|Out-Null
    $derive=[Security.Cryptography.Rfc2898DeriveBytes]::new($KeyBytes,$salt,100000,[Security.Cryptography.HashAlgorithmName]::SHA256);$key=$derive.GetBytes(32)
    $aes=[Security.Cryptography.Aes]::Create();$aes.KeySize=256;$aes.Key=$key;$aes.IV=$iv;$aes.Mode='CBC';$aes.Padding='PKCS7'
    $decryptor=$aes.CreateDecryptor();$crypto=[Security.Cryptography.CryptoStream]::new($input,$decryptor,'Read')
    try{$crypto.CopyTo($output)}finally{$crypto.Dispose();$decryptor.Dispose();$aes.Dispose();$derive.Dispose()}
  }finally{$input.Dispose();$output.Dispose()}
}

if(-not $LatestRunDirectory){
  $base=[string]$config.IndependentBackupDirectory
  $LatestRunDirectory=(Get-ChildItem -LiteralPath $base -Directory|Sort-Object Name -Descending|Select-Object -First 1).FullName
}
if(-not $LatestRunDirectory){throw 'No Staging backup run found.'}
$encrypted=Join-Path $LatestRunDirectory 'staging-database.dump.enc'
if(-not (Test-Path -LiteralPath $encrypted)){throw 'Encrypted database dump missing.'}
$plain=Join-Path $LatestRunDirectory 'staging-database.restore.dump'
Unprotect-AesFile $encrypted $plain $keyBytes

$container='mybooking-staging-restore-'+[guid]::NewGuid().ToString('N').Substring(0,10)
try{
  docker run -d --name $container --network none -e POSTGRES_PASSWORD=local -e POSTGRES_DB=postgres postgres:17.6-bookworm|Out-Null
  $ready=$false
  for($i=0;$i-lt60;$i++){docker exec $container pg_isready -U postgres -d postgres 2>$null|Out-Null;if($LASTEXITCODE-eq 0){$ready=$true;break}}
  if(-not $ready){throw 'Disposable restore database did not become ready.'}
  $roleSql="CREATE ROLE authenticated NOLOGIN; CREATE ROLE anon NOLOGIN; CREATE ROLE service_role NOLOGIN; CREATE ROLE booking_api NOLOGIN; CREATE SCHEMA IF NOT EXISTS auth;"
  $roleSql|docker exec -i $container psql -v ON_ERROR_STOP=1 -U postgres -d postgres
  docker cp $plain $container`:/restore.dump
  docker exec $container pg_restore --clean --if-exists --no-owner --no-acl -U postgres -d postgres /restore.dump
  if($LASTEXITCODE-ne 0){throw 'pg_restore failed.'}
  $assertions='DO $restore$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname=''public'' AND c.relname=''profiles'') THEN RAISE EXCEPTION ''profiles missing after restore''; END IF; END $restore$;'
  $assertions|docker exec -i $container psql -v ON_ERROR_STOP=1 -U postgres -d postgres
  [pscustomobject]@{status='PASS';containerRemoved=$true;sourceBackup=$LatestRunDirectory}|ConvertTo-Json -Compress
}finally{docker rm -f $container 2>$null|Out-Null;Remove-Item -LiteralPath $plain -Force -ErrorAction SilentlyContinue}
