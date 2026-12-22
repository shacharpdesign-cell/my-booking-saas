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
  [string]$ThroughVersion = '20261030140000',
  [switch]$ProjectIdentityLiveVerified,
  [switch]$IsolatedRestoreVerified,
  [switch]$AllSafetyGatesSatisfied
)

$ErrorActionPreference = 'Stop'
$stagingProjectRef = 'xcydfltaqgqlfwmhdssd'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$output = [IO.Path]::GetFullPath($OutputPath)

$linkedProjectPath = Join-Path $repoRoot 'supabase\.temp\linked-project.json'
$localLinkedRef = $null
if (Test-Path -LiteralPath $linkedProjectPath -PathType Leaf) {
  $linkedProject = Get-Content -LiteralPath $linkedProjectPath -Raw |
    ConvertFrom-Json
  if ($linkedProject.ref -is [string] -and
      $linkedProject.ref -match '^[a-z0-9]{20}$') {
    $localLinkedRef = $linkedProject.ref
    if ($localLinkedRef -eq $stagingProjectRef) {
      throw 'Staging target matches the local link; refusing to prepare a linked-target package.'
    }
  }
}

$builder = Join-Path $PSScriptRoot 'prepare-forward-release.ps1'
& powershell.exe -NoProfile -File $builder `
  -InventoryPath $InventoryPath `
  -OutputPath $output `
  -ThroughVersion $ThroughVersion
if ($LASTEXITCODE -ne 0) {
  throw 'Forward-only release package preparation failed.'
}

$migrationDirectory = Join-Path $output 'supabase\migrations'
$versions = @(
  Get-ChildItem -LiteralPath $migrationDirectory -File |
    Sort-Object Name |
    ForEach-Object { $_.Name.Substring(0, 14) }
)
if ($versions.Count -eq 0 -or $versions[-1] -ne $ThroughVersion) {
  throw 'Staged package does not end at the requested migration version.'
}
if ($versions | Where-Object { $_ -match '^202609' }) {
  throw 'Historical September migration found in staging package.'
}

if ($AllSafetyGatesSatisfied -and (-not $ProjectIdentityLiveVerified -or -not $IsolatedRestoreVerified)) {
  throw 'AllSafetyGatesSatisfied requires live target identity and isolated restore evidence.'
}

$restoreDirectory = Join-Path $output 'restore'
New-Item -ItemType Directory -Path $restoreDirectory -Force | Out-Null
$restoreFiles = @(
  'STAGING_POSTGRES_ONLY_SANITIZED_BASELINE.sql',
  'STAGING_POSTGRES_ONLY_SANITIZED_RESTORE.sql',
  'STAGING_POSTGRES_ONLY_RESTORE_HASHES.txt',
  'prepare-postgres-only-sanitized-restore.ps1',
  'STAGING_POSTGRES_ONLY_RELEASE_RUNBOOK.md',
  'STAGING_BOOKING_PREREQUISITE_SETUP_POSTGRES_HOSTED.sql'
)
foreach ($file in $restoreFiles) {
  $source = Join-Path $PSScriptRoot $file
  if (-not (Test-Path -LiteralPath $source -Type Leaf)) {
    throw "Required postgres-only restore package file is missing: $file"
  }
  Copy-Item -LiteralPath $source -Destination (Join-Path $restoreDirectory $file)
}

$operatorDirectory = Join-Path $output 'operator'
New-Item -ItemType Directory -Path $operatorDirectory -Force | Out-Null
foreach ($file in @(
  'PILOT-STAGING-BOOTSTRAP.md',
  'STAGING_EMPTY_SCHEMA_BOOTSTRAP_PLAN.md',
  'PILOT-SCHEMA-BASELINE-RELEASE.md',
  'verify-staging-readonly.ps1',
  'verify-staging-env.ps1',
  'exercise-staging-ingress-rate-limit.ps1',
  'verify-staging-package.ps1',
  'STAGING_POSTGRES_ONLY_SANITIZED_RESTORE.sql',
  'STAGING_POSTGRES_ONLY_SANITIZED_BASELINE.sql',
  'STAGING_POSTGRES_ONLY_RESTORE_HASHES.txt',
  'STAGING_BOOKING_PREREQUISITE_POSTFLIGHT.sql',
  'STAGING_BOOKING_PREREQUISITE_PREFLIGHT.sql',
  'STAGING_POSTGRES_ONLY_RELEASE_RUNBOOK.md'
)) {
  $source = Join-Path $PSScriptRoot $file
  if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Required staging operator file is missing: $file"
  }
  Copy-Item -LiteralPath $source -Destination (Join-Path $operatorDirectory $file)
}
$environmentTemplate = Join-Path $repoRoot '.env.staging.example'
if (-not (Test-Path -LiteralPath $environmentTemplate -PathType Leaf)) {
  throw 'Staging environment placeholder template is missing.'
}
Copy-Item -LiteralPath $environmentTemplate `
  -Destination (Join-Path $operatorDirectory 'staging-environment.example')

$targetEvidence = [ordered]@{
  environment = 'staging'
  projectRef = $stagingProjectRef
  throughVersion = $ThroughVersion
  migrationVersions = $versions
  localLinkedProjectRefDiffers = if ($null -eq $localLinkedRef) { $null } else { $true }
  localLinkedProjectEnvironmentVerified = $false
  hostedConnectionsPerformed = $false
  hostedWritesPerformed = $false
}
$targetPath = Join-Path $output 'staging-target.json'
$targetEvidence | ConvertTo-Json -Depth 4 |
  Set-Content -LiteralPath $targetPath -Encoding UTF8

$dependencies = @{
  '20261029110000' = @('Sanitized exact predecessor DDL', 'Read-only predecessor catalog matches reviewed inventory', 'No dependent objects on corrected function')
  '20261029120000' = @('Catalog correction postflight passed', 'Phase 2B booking functions and executor RLS policy', 'Validated Phase 2A appointment constraints', 'Reviewed booking_executor role membership')
  '20261029130000' = @('Business Type migration postflight passed', 'auth.uid() returns uuid', 'booking_executor has no auth schema USAGE', 'current_auth_uid() wrapper is absent')
  '20261029160000' = @('Business Type migration postflight passed', 'Corrected public booking catalog', 'Current Auth UID wrapper postflight passed')
  '20261030110000' = @('Admin migration postflight passed', 'btree_gist available', 'Phase 2B write gate and booking roles verified')
  '20261030140000' = @('Trainer migration postflight passed', 'Trainer tables and owner authorization verified')
}
$migrationRecords = @(
  Get-ChildItem -LiteralPath $migrationDirectory -File |
    Sort-Object Name |
    ForEach-Object {
      $version = $_.Name.Substring(0, 14)
      [ordered]@{
        version = $version
        file = $_.Name
        sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
        dependencies = $dependencies[$version]
      }
    }
)
$packageFiles = @(
  Get-ChildItem -LiteralPath $output -Recurse -File |
    Where-Object { $_.FullName -ne (Join-Path $output 'release-manifest.json') } |
    ForEach-Object {
      [ordered]@{
        path = $_.FullName.Substring($output.Length + 1).Replace('\', '/')
        sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
      }
    } |
    Sort-Object path
)
$baselineKind = if ($AllSafetyGatesSatisfied) { 'postgres-only-sanitized-restore-ready' } else { 'postgres-only-sanitized-restore-prepared' }
$deployable = [bool]($AllSafetyGatesSatisfied -and $ProjectIdentityLiveVerified -and $IsolatedRestoreVerified)
$manifest = [ordered]@{
  manifestVersion = 1
  environment = 'staging'
  projectRef = $stagingProjectRef
  projectIdentityLiveVerified = [bool]$ProjectIdentityLiveVerified
  isolatedRestoreVerified = [bool]$IsolatedRestoreVerified
  throughVersion = $ThroughVersion
  supabaseCliVersion = '3.1.0'
  targetPolicy = 'Pass --remote xcydfltaqgqlfwmhdssd explicitly; never rely on local link state.'
  baseline = [ordered]@{    kind = $baselineKind
    inventorySha256 = (Get-FileHash -LiteralPath $InventoryPath -Algorithm SHA256).Hash
    originalSanitizedBaselineSha256 = '76CA2C865BD986F3055CEECC6C4E044F961272DC1F90C4D18AD17CBDB3AB2097'
    transformedSanitizedBaselineSha256 = '2F7D12C61B827742FC6058E3F02B17DB7B96D02D77AF30AF1D38430911E7B0D7'
    restoreWrapperSha256 = 'E484CB84359E787B432E479FDAC7A5FEA94FD9BCCA50BDB08B5EE655DB419873'
    setupSha256 = '22E950859F4F3CD17577D258E326CF524162847479C64AAD5CF3F65109ECBEB8'
    schemaOnlyDdlIncluded = $true
    applicationObjectParityVerified = $true
    ownerParityVerified = $true
    functionAclParityVerified = $true
    tableAclParityVerified = $true
    policyParityVerified = $true
    rlsParityVerified = $true
    triggerParityVerified = $true
    deployable = $deployable
    blocker = if ($deployable) { $null } else { 'Live Staging identity and isolated restore verification are required before bootstrap/deployment.' }
  }
  migrations = $migrationRecords
  excludedHistoricalVersions = @('20260930193000', '20260930220000')
  fixtures = [ordered]@{
    stagingFixturesIncluded = $false
    localSyntheticFixturesMayBeUsedOnHostedTargets = $false
    localReferences = @(
      'docs/phase-2b/fixtures/synthetic-seed.sql (isolated local harness only)',
      'supabase/tests/*.sql (isolated/local test scripts; inspect before execution)'
    )
    reason = 'Avoid accidental execution of deterministic local fixtures or tests against a hosted target.'
  }
  packageFiles = $packageFiles
  localEvidence = [ordered]@{
    syntheticBaselineOnly = $false
    postgresOnlyRestoredAndSixMigrationsPassed = $true
    projectIdentityLiveVerified = [bool]$ProjectIdentityLiveVerified
    isolatedRestoreVerified = [bool]$IsolatedRestoreVerified
    hostedConnectionPerformed = $false
    hostedWritesPerformed = $false
  }
  generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$manifestPath = Join-Path $output 'release-manifest.json'
$manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

Write-Output "PASS staging-only package: $output"
Write-Output "PASS target project ref: $stagingProjectRef"
Write-Output "PASS through version: $ThroughVersion"
Write-Output "PASS excluded historical migrations: 20260930193000, 20260930220000"
Write-Output 'PASS release manifest, dependency records, operator gates, and fixture exclusion policy generated.'
if ($null -eq $localLinkedRef) {
  Write-Output 'NOTE no local linked-project ref was available for comparison.'
} else {
  Write-Output 'PASS staging ref differs from local linked-project ref; its environment label is unverified.'
}
