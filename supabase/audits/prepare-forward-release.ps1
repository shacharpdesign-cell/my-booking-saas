param(
  [Parameter(Mandatory = $true)]
  [string]$InventoryPath,
  [Parameter(Mandatory = $true)]
  [string]$OutputPath,
  [ValidateSet(
    '20261029110000',
    '20261029120000',
    '20261029130000',
    '20261029160000',
    '20261030110000',
    '20261030140000'
  )]
  [string]$ThroughVersion = '20261030140000'
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$inventoryItem = Get-Item -LiteralPath $InventoryPath -ErrorAction Stop
if ($inventoryItem.PSIsContainer) {
  throw 'InventoryPath must identify a file.'
}
$inventory = $inventoryItem.FullName
$output = [IO.Path]::GetFullPath($OutputPath)

$expectedInventoryHash = 'AC5A4B937D53A4199643D2E455E49F2B2AB6D46DC5D43CA7311ECC89E3DEF390'
$forwardMigrations = @(
  [pscustomobject]@{
    Version = '20261029110000'
    File = '20261029110000_public_booking_policy_catalog_correction.sql'
    Sha256 = '42031577CB62C2C92E3046DBDC405C966697E2B7D809EFE8DC943D497C8A5BCA'
  },
  [pscustomobject]@{
    Version = '20261029120000'
    File = '20261029120000_business_type.sql'
    Sha256 = '43E0B171A96CE59D5667F8CFBB57484E5B9737ED1B27117776C547BDC8D6AA87'
  },
  [pscustomobject]@{
    Version = '20261029130000'
    File = '20261029130000_current_auth_uid_wrapper.sql'
    Sha256 = 'C1F00C3D8B894A445BF89B94E367AE1573BC97590F887CEE7C422819D7C20427'
  },
  [pscustomobject]@{
    Version = '20261029160000'
    File = '20261029160000_platform_admin_mvp.sql'
    Sha256 = 'B9D71056DF8C231E4D212B3751B2ACDF36AB6BF223ED9C7343F5A0AE28FD231D'
  },
  [pscustomobject]@{
    Version = '20261030110000'
    File = '20261030110000_trainer_sessions_mvp.sql'
    Sha256 = '60057C5E0BE1C9F7CF3226C9BF40667CDFB13D6182B0EE97949EA22112D7C6CE'
  },
  [pscustomobject]@{
    Version = '20261030140000'
    File = '20261030140000_trainer_series_listing.sql'
    Sha256 = 'B952E8FD113E59D66A3C25F7827D983C4DFAB9958F54FA5600A1CE044C1953F8'
  }
)

$historicalMigrations = @(
  [pscustomobject]@{
    Version = '20260930193000'
    File = '20260930193000_business_customer_information.sql'
    Sha256 = '72DF9978AE083FD0E50D8FBC4666C5A9ECF54891EA659C98EF005492CB2AC172'
    ExpectedCurrentSha256 = '72DF9978AE083FD0E50D8FBC4666C5A9ECF54891EA659C98EF005492CB2AC172'
    Disposition = 'Excluded; execution is documented but no primary receipt was found.'
  },
  [pscustomobject]@{
    Version = '20260930220000'
    File = '20260930220000_public_booking_policy.sql'
    OriginalSha256 = '8FBF364DEB57DFD90DA783C2AE3A9B8FE34166839D9F7DDEC5574DAA84C7941E'
    CurrentSha256 = '6687EFEBF282CAC96350C72FEE7705DA663A50F5ED94DDD3C2EE9863D7E3A35A'
    ExpectedCurrentSha256 = '6687EFEBF282CAC96350C72FEE7705DA663A50F5ED94DDD3C2EE9863D7E3A35A'
    Disposition = 'Excluded; exact hosted execution state is unknown.'
  }
)

if ((Get-FileHash -LiteralPath $inventory -Algorithm SHA256).Hash -ne $expectedInventoryHash) {
  throw 'Hosted inventory hash differs from the reviewed evidence; refusing to build the release package.'
}
if (Test-Path -LiteralPath $output) {
  throw "Output path already exists; choose a new empty path: $output"
}

$migrationSource = Join-Path $repoRoot 'supabase\migrations'
foreach ($migration in $forwardMigrations) {
  $source = Join-Path $migrationSource $migration.File
  if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Required forward migration is missing: $source"
  }
  if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $migration.Sha256) {
    throw "Forward migration differs from its reviewed SHA-256: $($migration.File)"
  }
}
foreach ($migration in $historicalMigrations) {
  $source = Join-Path $migrationSource $migration.File
  if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Required historical file is missing; refusing to alter the reviewed package basis: $source"
  }
  if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $migration.ExpectedCurrentSha256) {
    throw "Historical migration differs from its documented current hash: $($migration.File)"
  }
}

$throughIndex = -1
for ($index = 0; $index -lt $forwardMigrations.Count; $index++) {
  if ($forwardMigrations[$index].Version -eq $ThroughVersion) {
    $throughIndex = $index
    break
  }
}
if ($throughIndex -lt 0) {
  throw "Unknown release cutoff version: $ThroughVersion"
}
$selectedMigrations = @($forwardMigrations[0..$throughIndex])

New-Item -ItemType Directory -Path $output | Out-Null
$releaseMigrationDir = Join-Path $output 'supabase\migrations'
New-Item -ItemType Directory -Path $releaseMigrationDir -Force | Out-Null

foreach ($migration in $selectedMigrations) {
  $source = Join-Path $migrationSource $migration.File
  $destination = Join-Path $releaseMigrationDir $migration.File
  Copy-Item -LiteralPath $source -Destination $destination
  if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $migration.Sha256) {
    throw "Copied migration hash mismatch: $($migration.File)"
  }
}

$configPath = Join-Path $output 'supabase\config.toml'
@'
project_id = "pilot-forward-release"

[db]
major_version = 17

[db.migrations]
enabled = true
schema_paths = []
'@ | Set-Content -LiteralPath $configPath -Encoding ASCII

$inventoryFileHash = (Get-FileHash -LiteralPath $inventory -Algorithm SHA256).Hash
$manifest = [ordered]@{
  baseline = [ordered]@{
    kind = 'catalog-evidence-only'
    inventoryFile = [IO.Path]::GetFileName($inventory)
    inventorySha256 = $inventoryFileHash
    migrationHistory = 'Absent in supplied inventory; no historical rows inferred or created.'
    hostedProjectIdentity = 'Not present in the inventory; verify independently before any hosted operation.'
  }
  release = [ordered]@{
    throughVersion = $ThroughVersion
    supabaseCliVersion = '3.1.0'
    supabaseCliRelease = 'https://github.com/supabase/cli/releases/tag/v3.1.0'
    migrations = $selectedMigrations
    excludedHistoricalMigrations = $historicalMigrations
    cliFirstPush = 'Creates the CLI history table if absent and applies only the migrations in this package.'
    noSchemaBaselineMigration = $true
  }
  generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$manifestPath = Join-Path $output 'baseline-evidence.json'
$manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

$actualMigrations = @(
  Get-ChildItem -LiteralPath $releaseMigrationDir -File |
    Sort-Object Name |
    Select-Object -ExpandProperty Name
)
$expectedMigrations = @($selectedMigrations | Sort-Object File | Select-Object -ExpandProperty File)
if (($actualMigrations -join "`n") -ne ($expectedMigrations -join "`n")) {
  throw 'Generated migration directory contains an unexpected file set.'
}
if (Get-ChildItem -LiteralPath $output -Recurse -File |
    Where-Object { $_.Name -match '20260930193000|20260930220000' }) {
  throw 'A historical migration was copied into the forward-only release package.'
}

Write-Output "PASS forward-only package: $output"
Write-Output "PASS inventory SHA-256: $inventoryFileHash"
foreach ($migration in $selectedMigrations) {
  Write-Output "PASS $($migration.Version) $($migration.Sha256) $($migration.File)"
}
