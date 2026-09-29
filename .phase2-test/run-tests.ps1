$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$composeFile = Join-Path $PSScriptRoot 'docker-compose.yml'
$staticValidator = Join-Path $PSScriptRoot 'validate-static.ps1'
$phase2aSource = Join-Path $repoRoot 'docs/phase-2a/proposed-migration.sql'
$phase2bMigration = Join-Path $repoRoot 'docs/phase-2b/proposed-migration.sql'
$phase2bAssertions = Join-Path $PSScriptRoot 'phase2b/assertions.sql'
$phase2bFixtures = Join-Path $repoRoot 'docs/phase-2b/fixtures/synthetic-seed.sql'

function Assert-PathInsideRepo([string]$Path) {
  $fullPath = [IO.Path]::GetFullPath($Path)
  if (-not $fullPath.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Refusing to use a path outside the checked-out repository.'
  }
}

function Invoke-DockerCompose([string[]]$Arguments, [switch]$AllowFailure) {
  & docker compose -f $composeFile -p $script:composeProject @Arguments
  $exit = $LASTEXITCODE
  if ($exit -ne 0 -and -not $AllowFailure) {
    throw "Disposable Docker Compose command failed with exit code $exit."
  }
  return $exit
}

function Invoke-SqlFile([string]$Database, [string]$RelativePath) {
  if ($RelativePath -notmatch '^[A-Za-z0-9._/-]+$') {
    throw 'Refusing unexpected SQL path.'
  }
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d',$Database,'-v','ON_ERROR_STOP=1','-f',"/workspace/$RelativePath")
}

function Initialize-Baseline([string]$Database) {
  Invoke-SqlFile $Database '.phase2-test/phase2a/current-baseline.sql'
  Invoke-SqlFile $Database '.phase2-test/phase2a/synthetic-baseline-data.sql'
}

function Apply-Phase2A([string]$Database, [string]$MigrationPath) {
  Invoke-SqlFile $Database $MigrationPath
}

function Assert-ExpectedMigrationFailure([string]$Database, [string]$MigrationPath, [string]$Reason, [string]$RollbackAssertions = '.phase2-test/phase2a/rollback-assertions.sql') {
  $exit = Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d',$Database,'-v','ON_ERROR_STOP=1','-f',"/workspace/$MigrationPath") -AllowFailure
  if ($exit -eq 0) { throw "Expected Phase 2A migration failure did not occur: $Reason" }
  Invoke-SqlFile $Database $RollbackAssertions
  Write-Output "PASS migration rollback: $Reason"
}

Push-Location $repoRoot
$started = $false
try {
  & $staticValidator
  if ($LASTEXITCODE -ne 0) { throw 'Static harness validation failed; Docker was not started.' }

  foreach ($path in @($phase2aSource,$phase2bMigration,$phase2bAssertions,$phase2bFixtures)) {
    Assert-PathInsideRepo $path
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
      throw "Required reviewed test input is missing: $([IO.Path]::GetRelativePath($repoRoot,$path)). No container was started."
    }
  }

  if ($env:DATABASE_URL -or $env:SUPABASE_DB_URL -or $env:POSTGRES_URL) {
    throw 'Refusing to start: database URL environment variables are set. The harness never consumes external database URLs.'
  }

  $contextJson = & docker context inspect --format '{{json .Endpoints.docker.Host}}'
  if ($LASTEXITCODE -ne 0) { throw 'Unable to verify Docker context; refusing to start.' }
  $dockerHost = ($contextJson | ConvertFrom-Json)
  if ($dockerHost -notmatch '^(npipe:|unix://)') {
    throw 'Refusing remote Docker context. Only a local named-pipe or Unix-socket Docker endpoint is accepted.'
  }

  $script:runId = [guid]::NewGuid().ToString('N').Substring(0,12)
  $script:composeProject = "phase2-local-$runId"
  if ($script:composeProject -notmatch '^phase2-local-[a-f0-9]{12}$') {
    throw 'Generated disposable project identity failed validation.'
  }
  $env:PHASE2_RUN_ID = $runId

  Invoke-DockerCompose @('up','-d','--wait')
  $started = $true
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-f','/phase2/bootstrap/00-roles.sql')

  $transformScript = Join-Path $PSScriptRoot 'phase2a/transform-migration.ps1'
  $workDir = Join-Path $PSScriptRoot '.work'
  New-Item -ItemType Directory -Force -Path $workDir | Out-Null
  $transformed = Join-Path $workDir 'phase2a-migration-synthetic.sql'
  & $transformScript -SourcePath $phase2aSource -OutputPath $transformed
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $transformed)) { throw 'Could not create the isolated synthetic-only Phase 2A migration copy.' }

  Initialize-Baseline 'phase2a_pass'
  Apply-Phase2A 'phase2a_pass' '.phase2-test/.work/phase2a-migration-synthetic.sql'
  Invoke-SqlFile 'phase2a_pass' '.phase2-test/phase2a/assertions.sql'
  Write-Output 'PASS Phase 2A success and write-barrier assertions'

  Initialize-Baseline 'phase2a_extra_appointment'
  Invoke-SqlFile 'phase2a_extra_appointment' '.phase2-test/phase2a/failure-extra-appointment.sql'
  Assert-ExpectedMigrationFailure 'phase2a_extra_appointment' '.phase2-test/.work/phase2a-migration-synthetic.sql' 'unbound extra appointment'

  Initialize-Baseline 'phase2a_extra_orphan'
  Invoke-SqlFile 'phase2a_extra_orphan' '.phase2-test/phase2a/failure-extra-orphan.sql'
  Assert-ExpectedMigrationFailure 'phase2a_extra_orphan' '.phase2-test/.work/phase2a-migration-synthetic.sql' 'unapproved extra orphan profile'

  Initialize-Baseline 'phase2b_privilege_drift'
  Apply-Phase2A 'phase2b_privilege_drift' '.phase2-test/.work/phase2a-migration-synthetic.sql'
  Invoke-SqlFile 'phase2b_privilege_drift' '.phase2-test/phase2b/inherited-service-role-grant.sql'
  Assert-ExpectedMigrationFailure 'phase2b_privilege_drift' 'docs/phase-2b/proposed-migration.sql' 'unexpected effective grants and NOINHERIT role membership' '.phase2-test/phase2b/rollback-privilege-drift-assertions.sql'
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','phase2b_privilege_drift','-v','ON_ERROR_STOP=1','-f','/workspace/.phase2-test/phase2b/cleanup-inherited-service-role-grant.sql')

  Initialize-Baseline 'phase2b_custom_role_drift'
  Apply-Phase2A 'phase2b_custom_role_drift' '.phase2-test/.work/phase2a-migration-synthetic.sql'
  Invoke-SqlFile 'phase2b_custom_role_drift' '.phase2-test/phase2b/unreviewed-direct-writer-grant.sql'
  Assert-ExpectedMigrationFailure 'phase2b_custom_role_drift' 'docs/phase-2b/proposed-migration.sql' 'unreviewed custom-role appointment DML' '.phase2-test/phase2b/rollback-direct-writer-assertions.sql'
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','phase2b_custom_role_drift','-v','ON_ERROR_STOP=1','-f','/workspace/.phase2-test/phase2b/cleanup-direct-writer-grant.sql')

  Initialize-Baseline 'phase2b_membership_drift'
  Apply-Phase2A 'phase2b_membership_drift' '.phase2-test/.work/phase2a-migration-synthetic.sql'
  Invoke-SqlFile 'phase2b_membership_drift' '.phase2-test/phase2b/unreviewed-authenticated-membership.sql'
  Assert-ExpectedMigrationFailure 'phase2b_membership_drift' 'docs/phase-2b/proposed-migration.sql' 'NOINHERIT role membership to authenticated' '.phase2-test/phase2b/rollback-authenticated-membership-assertions.sql'
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','phase2b_membership_drift','-v','ON_ERROR_STOP=1','-f','/workspace/.phase2-test/phase2b/cleanup-authenticated-membership.sql')

  Initialize-Baseline 'phase2b_test'
  Apply-Phase2A 'phase2b_test' '.phase2-test/.work/phase2a-migration-synthetic.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2a/assertions.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/actors.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/precutover-role-fixture.sql'
  Invoke-SqlFile 'phase2b_test' 'docs/phase-2b/proposed-migration.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/fixture-loader.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/assertions.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/concurrency-setup.sql'

  foreach ($scenario in @('booking-same-slot','booking-partial-overlap','booking-vs-reschedule')) {
    & (Join-Path $PSScriptRoot 'phase2b/concurrency.ps1') -Scenario $scenario -ComposeProject $script:composeProject -RunId $script:runId
    if ($LASTEXITCODE -ne 0) { throw "Concurrency test failed: $scenario" }
  }

  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/dst-assertions.sql'
  Write-Output 'PASS Phase 2A, Phase 2B, RLS, fixture, DST and independent-session concurrency suite.'
} finally {
  if ($started -and $script:composeProject -match '^phase2-local-[a-f0-9]{12}$') {
    Invoke-DockerCompose @('down','--volumes','--remove-orphans') -AllowFailure | Out-Null
  }
  Remove-Item Env:PHASE2_RUN_ID -ErrorAction SilentlyContinue
  Pop-Location
}