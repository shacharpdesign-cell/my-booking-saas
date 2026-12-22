param(
  [Parameter(Mandatory = $true)]
  [string]$OutputDirectory,
  [switch]$OwnerApprovedReadOnlyRole
)

$ErrorActionPreference = 'Stop'
$templateDirectory = 'C:\Users\shach\.copilot\schema-export\production-templates'
$service = Join-Path $templateDirectory 'pg_service.conf'
$passwordFile = Join-Path $templateDirectory 'pgpass.conf'
$bin = 'C:\Users\shach\.copilot\tools\postgresql-17.6-1-windows-x64\pgsql\bin'
$psql = Join-Path $bin 'psql.exe'
$dump = Join-Path $bin 'pg_dump.exe'
$gate = Join-Path $PSScriptRoot 'schema_export_gate.sql'
$productionHost = 'db.pgcfqexwnzbonydtyiey.supabase.co'
$expectedCaSha256 = '700723581420DD1AC98FD7E9AC529F0EF210EADCAF87FC868A3AD7D114C2F3B7'

if (-not $OwnerApprovedReadOnlyRole) {
  throw 'An owner-reviewed read-only role and indirect-privilege review are required.'
}
if (@(Get-ChildItem Env: | Where-Object { $_.Name -match '^PG' }).Count -gt 0) {
  throw 'Start a clean process without PG* environment variables.'
}

$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
function Assert-PrivateAcl([string]$Path) {
  $acl = Get-Acl -LiteralPath $Path
  if (-not $acl.AreAccessRulesProtected) {
    throw "Inherited permissions are not disabled on $Path."
  }
  $rules = @($acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
  if (@($rules | Where-Object {
    $_.AccessControlType -eq 'Allow' -and $_.IdentityReference.Value -ne $sid
  }).Count -gt 0 -or @($rules | Where-Object {
    $_.AccessControlType -eq 'Allow' -and $_.IdentityReference.Value -eq $sid
  }).Count -eq 0) {
    throw "Unexpected filesystem access on $Path."
  }
}

function Assert-NoReparseAncestor([string]$Path) {
  $item = Get-Item -LiteralPath $Path
  if (-not $item.PSIsContainer) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
      throw "Reparse points are not permitted in the path: $Path"
    }
    $item = $item.Directory
  }
  while ($null -ne $item) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
      throw "Reparse points are not permitted in the path: $Path"
    }
    $item = $item.Parent
  }
}

foreach ($file in @($service, $passwordFile, $psql, $dump, $gate)) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
    throw "Required local file is missing: $file"
  }
}
foreach ($path in @($templateDirectory, $service, $passwordFile)) {
  Assert-PrivateAcl $path
  Assert-NoReparseAncestor $path
}
if ((Get-FileHash -LiteralPath $psql -Algorithm SHA256).Hash -ne
    'DD76D288073BD17CCA68D67A03127AF6A6F0B235D3FAC8F2CB28D0292A76E803' -or
    (Get-FileHash -LiteralPath $dump -Algorithm SHA256).Hash -ne
    '9DE05135412AFFB6BCB6C0E1BE6C39CA90DE7AF27A5C7D7FBB98F2AF1B25AE3E') {
  throw 'Installed PostgreSQL client hash mismatch.'
}

$settings = @{}
$section = $false
foreach ($line in Get-Content -LiteralPath $service) {
  $line = $line.Trim()
  if ($line -eq '' -or $line.StartsWith('#')) { continue }
  if ($line -match '^\[([^\]]+)\]$') {
    if ($section -or $Matches[1] -ne 'prod_schema_export_ro') {
      throw 'Service file must contain only prod_schema_export_ro.'
    }
    $section = $true
    continue
  }
  if (-not $section -or $line -notmatch '^([a-z_]+)=(.+)$') {
    throw 'Service file contains an invalid entry.'
  }
  $key = $Matches[1]
  $value = $Matches[2].Trim()
  if ($settings.ContainsKey($key) -or $key -notin @(
      'host', 'port', 'dbname', 'user', 'sslmode', 'sslrootcert',
      'application_name', 'options')) {
    throw 'Service file contains an unexpected or duplicate option.'
  }
  $settings[$key] = $value
}
if (-not $section -or $settings.Count -ne 8 -or
    $settings['host'] -cne $productionHost -or $settings['port'] -cne '5432' -or
    $settings['dbname'] -cne 'postgres' -or $settings['sslmode'] -cne 'verify-full' -or
    $settings['options'] -cne '-c default_transaction_read_only=on' -or
    $settings['application_name'] -cne 'booking-schema-export-ro' -or
    $settings['user'] -cne 'booking_schema_export_ro' -or
    -not [IO.Path]::IsPathRooted($settings['sslrootcert']) -or
    -not (Test-Path -LiteralPath $settings['sslrootcert'] -PathType Leaf)) {
  throw 'Production service identity, approved login, TLS, or read-only settings are incomplete.'
}
Assert-PrivateAcl $settings['sslrootcert']
Assert-PrivateAcl (Split-Path -Parent $settings['sslrootcert'])
Assert-NoReparseAncestor $settings['sslrootcert']
$caHash = (Get-FileHash -LiteralPath $settings['sslrootcert'] -Algorithm SHA256).Hash
if ($caHash -cne $expectedCaSha256) {
  throw 'Configured Production CA file does not match the reviewed local fingerprint.'
}
try {
  $certificate = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 `
    -ArgumentList $settings['sslrootcert']
  $constraints = @($certificate.Extensions | Where-Object {
    $_ -is [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]
  })
  if ($constraints.Count -eq 0 -or
      -not $constraints[0].CertificateAuthority -or
      $certificate.NotBefore -gt (Get-Date) -or
      $certificate.NotAfter -le (Get-Date)) {
    throw 'Configured certificate is not a currently valid CA.'
  }
} catch {
  throw 'Configured Production CA is invalid, expired, or not a CA certificate.'
}
$credentialLines = @(Get-Content -LiteralPath $passwordFile | Where-Object {
  $_ -notmatch '^\s*(#|$)'
})
$credentialPrefix = 'db.pgcfqexwnzbonydtyiey.supabase.co:5432:postgres:booking_schema_export_ro:'
if ($credentialLines.Count -ne 1 -or
    -not $credentialLines[0].StartsWith($credentialPrefix, [StringComparison]::Ordinal) -or
    $credentialLines[0].Length -le $credentialPrefix.Length) {
  throw 'Exactly one matching protected Production credential entry is required.'
}

$output = (Get-Item -LiteralPath $OutputDirectory -ErrorAction Stop)
if (-not $output.PSIsContainer -or ($output.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
  throw 'OutputDirectory must be an existing, non-reparse-point directory.'
}
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path.TrimEnd('\')
if ($output.FullName.Equals($repo, [StringComparison]::OrdinalIgnoreCase) -or
    $output.FullName.StartsWith($repo + '\', [StringComparison]::OrdinalIgnoreCase)) {
  throw 'OutputDirectory must be outside the repository.'
}
Assert-PrivateAcl $output.FullName
Assert-NoReparseAncestor $output.FullName
$volumeRoot = [IO.Path]::GetPathRoot($output.FullName)
if ($volumeRoot -notmatch '^[A-Za-z]:\\$' -or -not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
  throw 'A local BitLocker-protected output volume must be verifiable.'
}
$volume = Get-BitLockerVolume -MountPoint $volumeRoot.Substring(0, 2)
if ($volume.ProtectionStatus.ToString() -ne 'On' -or
    $volume.VolumeStatus.ToString() -ne 'FullyEncrypted') {
  throw 'Output volume is not fully encrypted with protection enabled.'
}
$outputFile = Join-Path $output.FullName 'production-app-schema.raw.sql'
if (@(Get-ChildItem -LiteralPath $output.FullName -Force).Count -ne 0) {
  throw 'OutputDirectory must be empty; choose a fresh private output directory.'
}
$preflightLog = Join-Path $output.FullName 'preflight-diagnostic.log'
$dumpLog = Join-Path $output.FullName 'dump-diagnostic.log'

$serviceHash = (Get-FileHash -LiteralPath $service -Algorithm SHA256).Hash
$passHash = (Get-FileHash -LiteralPath $passwordFile -Algorithm SHA256).Hash
$caHash = (Get-FileHash -LiteralPath $settings['sslrootcert'] -Algorithm SHA256).Hash
$env:PGSERVICEFILE = $service
$env:PGPASSFILE = $passwordFile
try {
  $result = @(& $psql -X --no-password --dbname='service=prod_schema_export_ro' `
    -v ON_ERROR_STOP=1 -A -t -q -f $gate 2>$preflightLog)
  if ($LASTEXITCODE -ne 0 -or $result.Count -ne 1 -or
      $result[0].Trim() -cne ('PASS|' + $settings['user'])) {
    throw "Preflight blocked or failed: $($result -join ' '). Inspect the private diagnostic only if the result was a connection error."
  }
  if ((Get-FileHash -LiteralPath $service -Algorithm SHA256).Hash -ne $serviceHash -or
      (Get-FileHash -LiteralPath $passwordFile -Algorithm SHA256).Hash -ne $passHash -or
      (Get-FileHash -LiteralPath $settings['sslrootcert'] -Algorithm SHA256).Hash -ne $caHash) {
    throw 'Connection configuration changed after preflight.'
  }
  & $dump --no-password --dbname='service=prod_schema_export_ro' `
    --format=plain --schema-only --schema=public --schema=phase2_private `
    --exclude-extension='*' --file=$outputFile 2>$dumpLog
  if ($LASTEXITCODE -ne 0) {
    throw "Schema export failed; do not use partial output. Inspect private diagnostic: $dumpLog"
  }
  Write-Output "Raw schema export: $outputFile"
  Write-Output "SHA-256: $((Get-FileHash -LiteralPath $outputFile -Algorithm SHA256).Hash)"
  Write-Output 'Raw DDL requires independent secret/dependency review and sanitization before any restore.'
} finally {
  Remove-Item Env:\PGSERVICEFILE -ErrorAction SilentlyContinue
  Remove-Item Env:\PGPASSFILE -ErrorAction SilentlyContinue
}
