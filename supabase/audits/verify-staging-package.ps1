param(
  [Parameter(Mandatory = $true)]
  [string]$PackagePath,
  [string]$SupabaseCliPath
)

$ErrorActionPreference = 'Stop'
$package = (Resolve-Path -LiteralPath $PackagePath).Path
$manifestPath = Join-Path $package 'release-manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
  throw 'Release manifest is missing.'
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$expectedVersions = @(
  '20261029110000', '20261029120000', '20261029130000', '20261029160000',
  '20261030110000', '20261030140000'
)
$throughIndex = [Array]::IndexOf($expectedVersions, [string]$manifest.throughVersion)
if ($manifest.manifestVersion -ne 1 -or $manifest.environment -cne 'staging' -or
    $manifest.projectRef -cne 'xcydfltaqgqlfwmhdssd' -or
    $manifest.projectIdentityLiveVerified -notin @($false,$true) -or
    $manifest.isolatedRestoreVerified -notin @($false,$true) -or
    $throughIndex -lt 0 -or $manifest.supabaseCliVersion -cne '3.1.0') {
  throw 'Staging target, CLI pin, or manifest metadata does not match the reviewed release.'
}
if ($manifest.baseline.originalSanitizedBaselineSha256 -cne '76CA2C865BD986F3055CEECC6C4E044F961272DC1F90C4D18AD17CBDB3AB2097' -or
    $manifest.baseline.transformedSanitizedBaselineSha256 -cne '2F7D12C61B827742FC6058E3F02B17DB7B96D02D77AF30AF1D38430911E7B0D7' -or
    $manifest.baseline.restoreWrapperSha256 -cne 'E484CB84359E787B432E479FDAC7A5FEA94FD9BCCA50BDB08B5EE655DB419873' -or
    $manifest.baseline.setupSha256 -cne '717254914C250D90A50F2C9C652EE796446B2D2BAE2B6DC47A81F7AFA1FE262B' -or
    $manifest.baseline.schemaOnlyDdlIncluded -ne $true -or
    $manifest.baseline.applicationObjectParityVerified -ne $true -or
    $manifest.baseline.ownerParityVerified -ne $true -or
    $manifest.baseline.functionAclParityVerified -ne $true -or
    $manifest.baseline.tableAclParityVerified -ne $true -or
    $manifest.baseline.policyParityVerified -ne $true -or
    $manifest.baseline.rlsParityVerified -ne $true -or
    $manifest.baseline.triggerParityVerified -ne $true -or
    $manifest.fixtures.stagingFixturesIncluded -ne $false -or
    $manifest.fixtures.localSyntheticFixturesMayBeUsedOnHostedTargets -ne $false -or
    $manifest.localEvidence.hostedConnectionPerformed -ne $false -or
    $manifest.localEvidence.hostedWritesPerformed -ne $false) {
  throw 'Manifest safety gates were changed or the package incorrectly claims deployment readiness.'
}

if ($manifest.projectIdentityLiveVerified -eq $true -and $manifest.isolatedRestoreVerified -ne $true) {
  throw 'Live Staging identity cannot make the package deployable without isolated restore verification.'
}
if ($manifest.projectIdentityLiveVerified -ne $false -or
    $manifest.localEvidence.projectIdentityLiveVerified -ne $manifest.projectIdentityLiveVerified -or
    $manifest.isolatedRestoreVerified -ne $manifest.localEvidence.isolatedRestoreVerified) {
  throw 'Manifest live-identity/restore verification fields are inconsistent.'
}
if ($manifest.baseline.deployable -eq $true -and
    ($manifest.projectIdentityLiveVerified -ne $true -or $manifest.isolatedRestoreVerified -ne $true)) {
  throw 'Deployable manifest lacks both required live-identity and isolated-restore evidence.'
}

$requiredRestorePaths = @(
  'restore/STAGING_POSTGRES_ONLY_SANITIZED_BASELINE.sql',
  'restore/STAGING_POSTGRES_ONLY_SANITIZED_RESTORE.sql',
  'restore/STAGING_POSTGRES_ONLY_RESTORE_HASHES.txt',
  'restore/prepare-postgres-only-sanitized-restore.ps1',
  'restore/STAGING_BOOKING_PREREQUISITE_SETUP_POSTGRES_HOSTED.sql',
  'operator/STAGING_POSTGRES_ONLY_RELEASE_RUNBOOK.md'
)
foreach ($requiredRestorePath in $requiredRestorePaths) {
  if ($manifest.packageFiles.path -notcontains $requiredRestorePath) {
    throw "Package is missing required postgres-only restore artifact: $requiredRestorePath"
  }
}

$requiredVersions = @($expectedVersions[0..$throughIndex])
$manifestVersions = @($manifest.migrations | ForEach-Object { [string]$_.version })
if (($manifestVersions -join ',') -cne ($requiredVersions -join ',') -or
    ($manifest.excludedHistoricalVersions -join ',') -cne '20260930193000,20260930220000') {
  throw 'Migration order, prefix, or historical exclusion list is invalid.'
}

$manifestPaths = @()
foreach ($file in $manifest.packageFiles) {
  $relativePath = [string]$file.path
  if ([IO.Path]::IsPathRooted($relativePath) -or $relativePath -match '(^|/)\.\.(/|$)') {
    throw 'Manifest contains an unsafe package path.'
  }
  $path = Join-Path $package $relativePath.Replace('/', '\')
  if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or
      (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $file.sha256) {
    throw "Package file missing or hash mismatch: $relativePath"
  }
  $manifestPaths += $relativePath.Replace('\', '/')
}
$actualPaths = @(
  Get-ChildItem -LiteralPath $package -Recurse -File |
    Where-Object { $_.FullName -ne $manifestPath } |
    ForEach-Object { $_.FullName.Substring($package.Length + 1).Replace('\', '/') } |
    Sort-Object
)
if (($actualPaths -join "`n") -cne (@($manifestPaths | Sort-Object) -join "`n")) {
  throw 'Package contains unmanifested files or the manifest file list is incomplete.'
}

$migrationDirectory = Join-Path $package 'supabase\migrations'
$migrationFiles = @(
  Get-ChildItem -LiteralPath $migrationDirectory -File |
    Sort-Object Name
)
if ($migrationFiles.Count -ne $requiredVersions.Count) {
  throw 'Staged migration file count does not match the manifest prefix.'
}
for ($index = 0; $index -lt $migrationFiles.Count; $index++) {
  $record = $manifest.migrations[$index]
  if ($migrationFiles[$index].Name -cne $record.file -or
      $record.version -cne $requiredVersions[$index] -or
      (Get-FileHash -LiteralPath $migrationFiles[$index].FullName -Algorithm SHA256).Hash -cne $record.sha256) {
    throw 'Migration sequence or checksum does not match the signed-off manifest.'
  }
}
$config = Get-Content -LiteralPath (Join-Path $package 'supabase\config.toml') -Raw
if ($config -notmatch '(?m)^project_id\s*=\s*"pilot-forward-release"\s*$' -or
    (Test-Path -LiteralPath (Join-Path $package 'supabase\.temp\linked-project.json'))) {
  throw 'Package config or link-state safety check failed.'
}

if ($SupabaseCliPath) {
  if (-not (Test-Path -LiteralPath $SupabaseCliPath -PathType Leaf)) {
    throw 'Requested local Supabase CLI path does not exist.'
  }
  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = New-Object System.Diagnostics.ProcessStartInfo
  $process.StartInfo.FileName = (Resolve-Path -LiteralPath $SupabaseCliPath).Path
  $process.StartInfo.Arguments = '--version'
  $process.StartInfo.UseShellExecute = $false
  $process.StartInfo.CreateNoWindow = $true
  $process.StartInfo.RedirectStandardOutput = $true
  $process.StartInfo.RedirectStandardError = $true
  if (-not $process.Start()) { throw 'Could not launch the local Supabase CLI.' }
  $stdout = $process.StandardOutput.ReadToEnd()
  $stderr = $process.StandardError.ReadToEnd()
  $process.WaitForExit()
  $versionOutput = "$stdout`n$stderr"
  if ($process.ExitCode -ne 0 -or $versionOutput -notmatch '(^|\s)3\.1\.0(\s|$)') {
    throw 'Local Supabase CLI version is not the pinned 3.1.0 release.'
  }

  foreach ($helpArgs in @('db push --help','db dump --help')) {
    $helpProcess = New-Object System.Diagnostics.Process
    $helpProcess.StartInfo = New-Object System.Diagnostics.ProcessStartInfo
    $helpProcess.StartInfo.FileName = (Resolve-Path -LiteralPath $SupabaseCliPath).Path
    $helpProcess.StartInfo.Arguments = $helpArgs
    $helpProcess.StartInfo.UseShellExecute = $false
    $helpProcess.StartInfo.CreateNoWindow = $true
    $helpProcess.StartInfo.RedirectStandardOutput = $true
    $helpProcess.StartInfo.RedirectStandardError = $true
    if (-not $helpProcess.Start()) { throw "Could not launch Supabase CLI help: $helpArgs" }
    $helpStdout = $helpProcess.StandardOutput.ReadToEnd()
    $helpStderr = $helpProcess.StandardError.ReadToEnd()
    $helpProcess.WaitForExit()
    $helpOutput = "$helpStdout`n$helpStderr"
    if ($helpProcess.ExitCode -ne 0) { throw "Supabase CLI help failed: $helpArgs" }
    if ($helpArgs -eq 'db push --help' -and $helpOutput -notmatch '--dry-run' -or
        $helpArgs -eq 'db push --help' -and $helpOutput -notmatch '--remote') { throw 'Pinned CLI db push help lacks dry-run or remote targeting.' }
    if ($helpArgs -eq 'db dump --help' -and $helpOutput -notmatch '--data-only' -or
        $helpArgs -eq 'db dump --help' -and $helpOutput -notmatch '--role-only' -or
        $helpArgs -eq 'db dump --help' -and $helpOutput -notmatch '--remote') { throw 'Pinned CLI db dump help lacks data-only, role-only, or remote targeting.' }
  }
}

Write-Output "PASS staging package verified: $package"
Write-Output "PASS project ref evidence: $($manifest.projectRef); live identity remains unverified."
Write-Output "PASS migration prefix: $($requiredVersions -join ', ')"
Write-Output 'PASS all package payload checksums; no historical migrations, link-state, or synthetic fixture payload.'
Write-Output "BLOCKED deployment readiness: $($manifest.baseline.blocker)"
