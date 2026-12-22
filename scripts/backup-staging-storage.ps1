[CmdletBinding()]
param([switch]$AllowPublicNetwork)

$ErrorActionPreference = 'Stop'
$configPath = Join-Path $env:LOCALAPPDATA 'MyBooking\backup\staging-backup.xml'
if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { throw 'Secure Staging backup configuration is missing.' }
if (-not $AllowPublicNetwork) { throw 'Explicit -AllowPublicNetwork is required for Storage object export.' }

function ConvertFrom-Secure([System.Security.SecureString]$Secure) {
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
  try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

function Protect-AesFile([string]$InputFile,[string]$OutputFile,[byte[]]$KeyBytes) {
  $salt=[Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
  $iv=[Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
  $derive=[Security.Cryptography.Rfc2898DeriveBytes]::new($KeyBytes,$salt,100000,[Security.Cryptography.HashAlgorithmName]::SHA256)
  $key=$derive.GetBytes(32)
  $aes=[Security.Cryptography.Aes]::Create(); $aes.KeySize=256; $aes.Key=$key; $aes.IV=$iv; $aes.Mode='CBC'; $aes.Padding='PKCS7'
  $input=[IO.File]::OpenRead($InputFile); $output=[IO.File]::Create($OutputFile)
  try {
    $output.Write([byte[]](1,0,0,0),0,4); $output.Write($salt,0,$salt.Length); $output.Write($iv,0,$iv.Length)
    $encryptor=$aes.CreateEncryptor(); $crypto=[Security.Cryptography.CryptoStream]::new($output,$encryptor,'Write')
    try {$input.CopyTo($crypto); $crypto.FlushFinalBlock()} finally {$crypto.Dispose();$encryptor.Dispose()}
  } finally {$input.Dispose();$output.Dispose();$aes.Dispose();$derive.Dispose()}
}

$config=Import-Clixml -LiteralPath $configPath
$url=[string]$config.StagingSupabaseUrl
$key=ConvertFrom-Secure ([System.Security.SecureString]$config.StagingServiceRoleKey)
$keyBytes=[Convert]::FromBase64String((ConvertFrom-Secure ([System.Security.SecureString]$config.BackupEncryptionKeyB64)))
$destination=[string]$config.IndependentStorageDirectory
New-Item -ItemType Directory -Force -Path $destination | Out-Null
$timestamp=(Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
$runDirectory=Join-Path $destination $timestamp
New-Item -ItemType Directory -Force -Path $runDirectory | Out-Null
$headers=@{apikey=$key;Authorization="Bearer $key"}

$buckets=Invoke-RestMethod -Method Get -Uri "$url/storage/v1/bucket" -Headers $headers -TimeoutSec 30
$inventory=@()
foreach($bucket in $buckets){
  $offset=0
  while($true){
    $body=@{limit=1000;offset=$offset;sortBy=@{column='name';order='asc'}}|ConvertTo-Json -Depth 4
    $objects=Invoke-RestMethod -Method Post -Uri "$url/storage/v1/object/list/$($bucket.id)" -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 30
    if(-not $objects -or $objects.Count -eq 0){break}
    foreach($object in $objects){
      $name=[string]$object.name
      $encodedSegments=$name.Split('/')|ForEach-Object {[Uri]::EscapeDataString($_)}
      $encodedName=$encodedSegments -join '/'
      $uri="$url/storage/v1/object/$($bucket.id)/$encodedName"
      $plainPath=Join-Path $runDirectory ([guid]::NewGuid().ToString('N')+'.object')
      Invoke-WebRequest -Method Get -Uri $uri -Headers $headers -OutFile $plainPath -TimeoutSec 60
      $encryptedPath=$plainPath+'.enc'
      Protect-AesFile $plainPath $encryptedPath $keyBytes
      $hash=(Get-FileHash -LiteralPath $encryptedPath -Algorithm SHA256).Hash
      $objectSize = if ($object.metadata -and $object.metadata.size) { $object.metadata.size } else { $null }
      $inventory += [ordered]@{bucket=$bucket.id;name=$name;size=$objectSize;sha256=$hash;encryptedFile=[IO.Path]::GetFileName($encryptedPath)}
      Remove-Item -LiteralPath $plainPath -Force
    }
    if($objects.Count -lt 1000){break}
    $offset += $objects.Count
  }
}
[ordered]@{timestamp=$timestamp;environment='staging';objectCount=$inventory.Count;objects=$inventory}|ConvertTo-Json -Depth 8|Set-Content -LiteralPath (Join-Path $runDirectory 'inventory.json') -Encoding UTF8
[pscustomobject]@{status='PASS';timestamp=$timestamp;objectCount=$inventory.Count;runDirectory=$runDirectory}|ConvertTo-Json -Compress
