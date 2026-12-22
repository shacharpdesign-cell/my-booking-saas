[CmdletBinding()]
param([string]$OutputPath = (Join-Path $PSScriptRoot '..\build\staging-migration-manifest.json'))

$ErrorActionPreference = 'Stop'
$migrationDirectory = Join-Path $PSScriptRoot '..\supabase\migrations'
$versions = @(
  '20261215000000','20261215000001','20261216000000','20261218000000','20261219000000','20261221000000',
  '20261222000000','20261223000000','20261225000000','20261226000000','20261226010000','20261226020000',
  '20261226030000','20261226040000','20261227000000','20261227010000','20261228000000'
)

$output = [IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Force -Path (Split-Path $output) | Out-Null

$seen = @{}
$migrations = foreach ($version in $versions) {
  if ($seen.ContainsKey($version)) { throw "Duplicate migration version: $version" }
  $seen[$version] = $true
  $file = Get-ChildItem -LiteralPath $migrationDirectory -File |
    Where-Object { $_.Name.StartsWith($version + '_') }
  if ($file.Count -ne 1) { throw "Expected exactly one migration for $version; found $($file.Count)." }
  [ordered]@{
    version=$version
    file=$file.Name
    sha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    hostedStatus='PENDING_APPROVAL'
  }
}

if ((@($migrations).Count) -ne $versions.Count) { throw 'Migration manifest count mismatch.' }

$manifest = [ordered]@{
  environment='staging'
  projectRef='xcydfltaqgqlfwmhdssd'
  projectIdentityLiveVerified=$false
  deploymentApproved=$false
  hostedWritesPerformed=$false
  externalDeliveryEnabled=$false
  pilotMaintenanceModeRequired=$true
  appliedMigrations=@('20261215000000','20261215000001','20261216000000')
  pendingMigrations=@('20261218000000','20261219000000','20261221000000','20261222000000','20261223000000','20261225000000','20261226000000','20261226010000','20261226020000','20261226030000','20261226040000','20261227000000','20261227010000','20261228000000')
  migrations=@($migrations)
}

$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $output -Encoding UTF8
[pscustomobject]@{ status='PASS'; count=$versions.Count; output=$output } | ConvertTo-Json -Compress
