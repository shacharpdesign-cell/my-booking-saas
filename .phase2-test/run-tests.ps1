param(
  [switch]$TrainerApiIntegration,
  [switch]$DiagnoseUnfixedDeadlock
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$composeFile = Join-Path $PSScriptRoot 'docker-compose.yml'
$apiComposeFile = Join-Path $PSScriptRoot 'docker-compose.api-e2e.yml'
$staticValidator = Join-Path $PSScriptRoot 'validate-static.ps1'
$phase2aSource = Join-Path $repoRoot 'docs/phase-2a/proposed-migration.sql'
$phase2bMigration = Join-Path $repoRoot 'docs/phase-2b/proposed-migration.sql'
$phase2bAssertions = Join-Path $PSScriptRoot 'phase2b/assertions.sql'
$phase2bFixtures = Join-Path $repoRoot 'docs/phase-2b/fixtures/synthetic-seed.sql'
$previousPhase2RunId = $env:PHASE2_RUN_ID
$previousComposeDisableEnvFile = $env:COMPOSE_DISABLE_ENV_FILE
$runWorkDir = $null
$apiCaPath = $null
$apiImageContext = $null
$script:apiImageTag = $null
$script:composeFileArguments = @('-f', $composeFile)
$script:containerName = $null
. (Join-Path $PSScriptRoot 'docker-safety.ps1')

function Assert-PathInsideRepo([string]$Path) {
  $fullPath = [IO.Path]::GetFullPath($Path)
  if (-not $fullPath.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Refusing to use a path outside the checked-out repository.'
  }
}

function Invoke-DockerCompose([string[]]$Arguments, [switch]$AllowFailure) {
  & docker --context $script:dockerContext compose @script:composeFileArguments -p $script:composeProject @Arguments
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
  Initialize-Phase2ComposeEnvironment
  & $staticValidator
  if ($LASTEXITCODE -ne 0) { throw 'Static harness validation failed; Docker was not started.' }

  foreach ($path in @($phase2aSource,$phase2bMigration,$phase2bAssertions,$phase2bFixtures,
      (Join-Path $repoRoot 'supabase/migrations/20261029120000_business_type.sql'),
      (Join-Path $repoRoot 'supabase/tests/business_type_modules.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261029160000_platform_admin_mvp.sql'),
      (Join-Path $repoRoot 'supabase/tests/platform_admin_mvp.sql'),
      (Join-Path $repoRoot 'supabase/tests/weekly_hours_owner.sql'),
      (Join-Path $repoRoot 'supabase/tests/weekly_hours_availability.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261030110000_trainer_sessions_mvp.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261030140000_trainer_series_listing.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261215000000_full_product_foundations.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261215000001_multi_working_intervals.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261216000000_beauty_group_fitness_types.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261218000000_professional_group_fitness.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261222000000_notifications_automation.sql'),
      (Join-Path $repoRoot 'supabase/tests/notifications_automation.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261223000000_wellness_business_type.sql'),
      (Join-Path $repoRoot 'supabase/tests/wellness_business_type.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261225000000_whatsapp_cloud_infrastructure.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261226000000_waitlist_offers_readiness.sql'),
      (Join-Path $repoRoot 'supabase/tests/waitlist_offers_readiness.sql'),
      (Join-Path $repoRoot 'supabase/tests/whatsapp_cloud_infrastructure.sql'),
      (Join-Path $repoRoot 'supabase/tests/notifications_automation.sql'),
      (Join-Path $repoRoot 'supabase/tests/trainer_sessions_mvp.sql'),
      (Join-Path $PSScriptRoot 'phase2b/trainer-concurrency-setup.sql'),
      (Join-Path $PSScriptRoot 'phase2b/public-booking-policy-baseline.sql'),
      (Join-Path $PSScriptRoot 'phase2b/public-booking-policy-missing-prerequisite.sql'),
      (Join-Path $PSScriptRoot 'phase2b/public-booking-policy-rollback-assertions.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20260930220000_public_booking_policy.sql'),
      (Join-Path $repoRoot 'supabase/tests/public_booking_policy.sql'),
      (Join-Path $PSScriptRoot 'phase2b/public-booking-policy-hosted-grants.sql'),
      (Join-Path $PSScriptRoot 'phase2b/public-booking-policy-dependent-view.sql'),
      (Join-Path $PSScriptRoot 'phase2b/public-booking-policy-correction-rollback-assertions.sql'),
      (Join-Path $repoRoot 'supabase/migrations/20261029110000_public_booking_policy_catalog_correction.sql'),
      (Join-Path $repoRoot 'supabase/tests/public_booking_policy_correction.sql'),
      (Join-Path $repoRoot 'supabase/audits/public_booking_policy_reconciliation.sql'))) {
    Assert-PathInsideRepo $path
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
      throw "Required reviewed test input is missing: $path. No container was started."
    }
  }
  if ($TrainerApiIntegration) {
    foreach ($path in @(
        $apiComposeFile,
        (Join-Path $PSScriptRoot 'phase2b/trainer-api-integration-setup.sql'),
        (Join-Path $repoRoot 'e2e/trainer-api.integration.spec.js'),
        (Join-Path $repoRoot 'playwright.api.config.js'))) {
      Assert-PathInsideRepo $path
      if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required API integration artifact is missing: $path. No container was started."
      }
    }
    $apiOverrideNames = @(
      'BOOKING_DATABASE_URL','BOOKING_DATABASE_CA','BOOKING_RATE_LIMIT_SECRET',
      'PHASE2_E2E_DATABASE_URL','PHASE2_E2E_DATABASE_CA',
      'PHASE2_E2E_RATE_LIMIT_SECRET','PHASE2_E2E_TRAINER_SESSION_ID'
    )
    $activeApiOverrides = @($apiOverrideNames | Where-Object {
      -not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($_))
    })
    if ($activeApiOverrides.Count -gt 0) {
      throw "Refusing API integration with pre-set booking credential variables: $($activeApiOverrides -join ', ')."
    }
  }

  if ($env:DATABASE_URL -or $env:SUPABASE_DB_URL -or $env:POSTGRES_URL) {
    throw 'Refusing to start: database URL environment variables are set. The harness never consumes external database URLs.'
  }

  $dockerEndpointOverrideNames = @(
    'DOCKER_HOST',
    'DOCKER_CONTEXT',
    'DOCKER_TLS',
    'DOCKER_TLS_VERIFY',
    'DOCKER_CERT_PATH'
  )
  $activeDockerEndpointOverrides = @(
    foreach ($name in $dockerEndpointOverrideNames) {
      if (-not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) {
        $name
      }
    }
  )
  if ($activeDockerEndpointOverrides.Count -gt 0) {
    throw "Refusing Docker endpoint override environment variables: $($activeDockerEndpointOverrides -join ', '). Unset them before running the local harness."
  }

  $dockerContextOutput = & docker context show
  if ($LASTEXITCODE -ne 0) { throw 'Unable to determine the selected Docker context; refusing to start.' }
  $dockerContext = ($dockerContextOutput | Out-String).Trim()
  if ([string]::IsNullOrWhiteSpace($dockerContext)) { throw 'Selected Docker context is empty; refusing to start.' }
  Assert-Phase2LocalDockerContext $dockerContext
  Assert-Phase2ComposeEnvironment
  $script:dockerContext = $dockerContext

  $script:runId = [guid]::NewGuid().ToString('N').Substring(0,12)
  $script:composeProject = "phase2-local-$runId"
  $script:containerName = "phase2-isolated-$runId"
  if ($script:composeProject -notmatch '^phase2-local-[a-f0-9]{12}$') {
    throw 'Generated disposable project identity failed validation.'
  }
  if ($TrainerApiIntegration) {
    $script:composeFileArguments += @('-f', $apiComposeFile)
    $apiConfigOutput = & docker --context $script:dockerContext compose @script:composeFileArguments -p $script:composeProject --profile trainer-api-e2e config --format json
    if ($LASTEXITCODE -ne 0) { throw 'Could not validate API E2E Compose overlay; refusing to start.' }
    try { $apiConfig = ($apiConfigOutput | ConvertFrom-Json -ErrorAction Stop) } catch {
      throw 'API E2E Compose overlay returned invalid configuration.'
    }
    $apiRunner = $apiConfig.services.'trainer-api-e2e-runner'
    $apiServiceNames = @($apiConfig.services.PSObject.Properties.Name | Sort-Object)
    if ($apiConfig.services.db.network_mode -or
        $apiConfig.services.db.ports -or
        $apiRunner.ports -or
        $apiConfig.networks.'trainer-api-e2e'.internal -ne $true -or
        $apiRunner.network_mode -ne 'service:db' -or
        ($apiServiceNames -join ',') -ne 'db,trainer-api-e2e-runner,trainer-api-e2e-tls' -or
        $apiConfig.services.'trainer-api-e2e-tls'.network_mode -ne 'none') {
      throw 'API E2E profile must keep the database on an internal network with no published ports, run the app in the database network namespace, and keep the TLS initializer networkless.'
    }
    foreach ($apiMount in @($apiRunner.volumes)) {
      if ($apiMount.type -eq 'bind' -and -not $apiMount.read_only) {
        throw "API E2E runner bind mount must be read-only: $($apiMount.target)"
      }
      if ($apiMount.type -eq 'bind' -and ($apiMount.source -match '\.env' -or $apiMount.target -match '\.env')) {
        throw 'API E2E runner must not mount environment files.'
      }
    }
  }
  $cleanupRequired = $true
  $env:PHASE2_RUN_ID = $runId

  if ($TrainerApiIntegration) {
    # Build-time dependency install only; the runner container itself runs on the internal network.
    $apiImageContext = Join-Path (Join-Path $PSScriptRoot '.work') "api-image-$runId"
    Assert-PathInsideRepo $apiImageContext
    New-Item -ItemType Directory -Force -Path $apiImageContext | Out-Null
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'api-e2e/Dockerfile'), (Join-Path $repoRoot 'package.json'), (Join-Path $repoRoot 'package-lock.json') -Destination $apiImageContext
    $script:apiImageTag = "phase2-api-e2e-runner:$runId"
    & docker --context $script:dockerContext build --quiet -t $script:apiImageTag $apiImageContext | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the API E2E runner image.' }
    Remove-Item -LiteralPath $apiImageContext -Recurse -Force -ErrorAction SilentlyContinue
    Invoke-DockerCompose @('--profile','trainer-api-e2e','run','--rm','trainer-api-e2e-tls')
  }
  Invoke-DockerCompose @('up','-d','--wait')
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-f','/phase2/bootstrap/00-roles.sql')

  $transformScript = Join-Path $PSScriptRoot 'phase2a/transform-migration.ps1'
  $runWorkDir = Join-Path (Join-Path $PSScriptRoot '.work') "phase2-$runId"
  New-Item -ItemType Directory -Force -Path $runWorkDir | Out-Null
  $transformed = Join-Path $runWorkDir 'phase2a-migration-synthetic.sql'
  $transformedRelativePath = ".phase2-test/.work/phase2-$runId/phase2a-migration-synthetic.sql"
  & $transformScript -SourcePath $phase2aSource -OutputPath $transformed
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $transformed)) { throw 'Could not create the isolated synthetic-only Phase 2A migration copy.' }

  Initialize-Baseline 'phase2a_pass'
  Apply-Phase2A 'phase2a_pass' $transformedRelativePath
  Invoke-SqlFile 'phase2a_pass' '.phase2-test/phase2a/assertions.sql'
  Write-Output 'PASS Phase 2A success and write-barrier assertions'

  Initialize-Baseline 'phase2a_extra_appointment'
  Invoke-SqlFile 'phase2a_extra_appointment' '.phase2-test/phase2a/failure-extra-appointment.sql'
  Assert-ExpectedMigrationFailure 'phase2a_extra_appointment' $transformedRelativePath 'unbound extra appointment'

  Initialize-Baseline 'phase2a_extra_orphan'
  Invoke-SqlFile 'phase2a_extra_orphan' '.phase2-test/phase2a/failure-extra-orphan.sql'
  Assert-ExpectedMigrationFailure 'phase2a_extra_orphan' $transformedRelativePath 'unapproved extra orphan profile'

  Initialize-Baseline 'phase2b_privilege_drift'
  Apply-Phase2A 'phase2b_privilege_drift' $transformedRelativePath
  Invoke-SqlFile 'phase2b_privilege_drift' '.phase2-test/phase2b/inherited-service-role-grant.sql'
  Assert-ExpectedMigrationFailure 'phase2b_privilege_drift' 'docs/phase-2b/proposed-migration.sql' 'unexpected effective grants and NOINHERIT role membership' '.phase2-test/phase2b/rollback-privilege-drift-assertions.sql'
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','phase2b_privilege_drift','-v','ON_ERROR_STOP=1','-f','/workspace/.phase2-test/phase2b/cleanup-inherited-service-role-grant.sql')

  Initialize-Baseline 'phase2b_custom_role_drift'
  Apply-Phase2A 'phase2b_custom_role_drift' $transformedRelativePath
  Invoke-SqlFile 'phase2b_custom_role_drift' '.phase2-test/phase2b/unreviewed-direct-writer-grant.sql'
  Assert-ExpectedMigrationFailure 'phase2b_custom_role_drift' 'docs/phase-2b/proposed-migration.sql' 'unreviewed custom-role appointment DML' '.phase2-test/phase2b/rollback-direct-writer-assertions.sql'
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','phase2b_custom_role_drift','-v','ON_ERROR_STOP=1','-f','/workspace/.phase2-test/phase2b/cleanup-direct-writer-grant.sql')

  Initialize-Baseline 'phase2b_membership_drift'
  Apply-Phase2A 'phase2b_membership_drift' $transformedRelativePath
  Invoke-SqlFile 'phase2b_membership_drift' '.phase2-test/phase2b/unreviewed-authenticated-membership.sql'
  Assert-ExpectedMigrationFailure 'phase2b_membership_drift' 'docs/phase-2b/proposed-migration.sql' 'NOINHERIT role membership to authenticated' '.phase2-test/phase2b/rollback-authenticated-membership-assertions.sql'
  Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','phase2b_membership_drift','-v','ON_ERROR_STOP=1','-f','/workspace/.phase2-test/phase2b/cleanup-authenticated-membership.sql')

  Initialize-Baseline 'phase2b_test'
  Apply-Phase2A 'phase2b_test' $transformedRelativePath
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2a/assertions.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/actors.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/precutover-role-fixture.sql'
  Invoke-SqlFile 'phase2b_test' 'docs/phase-2b/proposed-migration.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/fixture-loader.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/assertions.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/business-type-catalog-before.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261029120000_business_type.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/business_type_modules.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261029160000_platform_admin_mvp.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/platform_admin_mvp.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/weekly_hours_owner.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/weekly_hours_availability.sql'
  Write-Output 'PASS weekly_hours owner RLS, schedule constraints, cross-tenant denial, persistence, and public availability.'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/concurrency-setup.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261030110000_trainer_sessions_mvp.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261030140000_trainer_series_listing.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261215000000_full_product_foundations.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261215000001_multi_working_intervals.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261216000000_beauty_group_fitness_types.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261218000000_professional_group_fitness.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261219000000_booking_growth_engine.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261221000000_smart_growth_actions.sql'
  Write-Output 'PASS notification harness: applying 20261222000000_notifications_automation.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261222000000_notifications_automation.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/notifications_automation.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261226010000_notification_operational_status.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/notification_operational_status.sql'
  Write-Output 'PASS notification harness: migration and notification SQL assertions completed'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261223000000_wellness_business_type.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/wellness_business_type.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261225000000_whatsapp_cloud_infrastructure.sql'
  Write-Output 'PASS waitlist harness: applying 20261226000000_waitlist_offers_readiness.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261226000000_waitlist_offers_readiness.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261226020000_waitlist_booking_api_grant.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261226030000_owner_waitlist_offer_consent.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261226040000_owner_onboarding_starter_services.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261229000000_barber_behavioral_smart_fill.sql'
  Invoke-SqlFile 'phase2b_test' 'docs/phase-2b/fixtures/barber-smart-fill-180x1000.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/barber_smart_fill.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/waitlist_offers_readiness.sql'
  Write-Output 'PASS waitlist harness: migration and waitlist/offer assertions completed'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/whatsapp_cloud_infrastructure.sql'
  Invoke-SqlFile 'phase2b_test' 'supabase/tests/trainer_sessions_mvp.sql'
  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/trainer-concurrency-setup.sql'

  $deadlockArguments = @{
    ComposeProject = $script:composeProject
    RunId = $script:runId
    DockerContext = $script:dockerContext
    DiagnoseUnfixed = $DiagnoseUnfixedDeadlock
  }
  if ($TrainerApiIntegration) { $deadlockArguments.ComposeOverrideFile = $apiComposeFile }
  & (Join-Path $PSScriptRoot 'phase2b/deadlock-reschedule.ps1') @deadlockArguments

  foreach ($scenario in @('booking-same-slot','booking-partial-overlap','booking-vs-reschedule','trainer-last-seat','trainer-capacity-vs-booking')) {
    $concurrencyArguments = @{
      Scenario = $scenario
      ComposeProject = $script:composeProject
      RunId = $script:runId
      DockerContext = $script:dockerContext
    }
    if ($TrainerApiIntegration) { $concurrencyArguments.ComposeOverrideFile = $apiComposeFile }
    & (Join-Path $PSScriptRoot 'phase2b/concurrency.ps1') @concurrencyArguments
    if ($LASTEXITCODE -ne 0) { throw "Concurrency test failed: $scenario" }
  }

  Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/dst-assertions.sql'

  Invoke-SqlFile 'public_booking_policy_test' '.phase2-test/phase2b/public-booking-policy-baseline.sql'
  Invoke-SqlFile 'public_booking_policy_test' 'supabase/migrations/20260930220000_public_booking_policy.sql'
  Invoke-SqlFile 'public_booking_policy_test' 'supabase/tests/public_booking_policy.sql'
  Invoke-SqlFile 'public_booking_policy_test' 'supabase/audits/public_booking_policy_reconciliation.sql'
  Write-Output 'PASS Public Booking Policy migration against synthetic minimum contract.'
  Write-Output 'PASS targeted SQL Editor reconciliation query executes against isolated PostgreSQL.'

  Invoke-SqlFile 'public_booking_policy_correction_test' '.phase2-test/phase2b/public-booking-policy-baseline.sql'
  Invoke-SqlFile 'public_booking_policy_correction_test' '.phase2-test/phase2b/public-booking-policy-hosted-grants.sql'
  Invoke-SqlFile 'public_booking_policy_correction_test' 'supabase/audits/public_booking_policy_reconciliation.sql'
  Invoke-SqlFile 'public_booking_policy_correction_test' 'supabase/migrations/20261029110000_public_booking_policy_catalog_correction.sql'
  Invoke-SqlFile 'public_booking_policy_correction_test' 'supabase/tests/public_booking_policy_correction.sql'
  Invoke-SqlFile 'public_booking_policy_correction_test' 'supabase/tests/public_booking_policy.sql'
  Invoke-SqlFile 'public_booking_policy_correction_test' 'supabase/audits/public_booking_policy_reconciliation.sql'
  Write-Output 'PASS forward Public Booking Policy correction against observed hosted grant shape.'

  Invoke-SqlFile 'public_booking_policy_dependency_test' '.phase2-test/phase2b/public-booking-policy-baseline.sql'
  Invoke-SqlFile 'public_booking_policy_dependency_test' '.phase2-test/phase2b/public-booking-policy-hosted-grants.sql'
  Invoke-SqlFile 'public_booking_policy_dependency_test' '.phase2-test/phase2b/public-booking-policy-dependent-view.sql'
  $policyDependencyExit = Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','public_booking_policy_dependency_test','-v','ON_ERROR_STOP=1','-f','/workspace/supabase/migrations/20261029110000_public_booking_policy_catalog_correction.sql') -AllowFailure
  if ($policyDependencyExit -eq 0) { throw 'Public Booking Policy correction unexpectedly dropped a depended-on catalog function.' }
  Invoke-SqlFile 'public_booking_policy_dependency_test' '.phase2-test/phase2b/public-booking-policy-correction-rollback-assertions.sql'
  Write-Output 'PASS Public Booking Policy correction safely rolls back when the function has a dependent view.'

  Invoke-SqlFile 'public_booking_policy_missing_prerequisite' '.phase2-test/phase2b/public-booking-policy-missing-prerequisite.sql'
  Invoke-SqlFile 'public_booking_policy_missing_prerequisite' 'supabase/audits/public_booking_policy_reconciliation.sql'
  $policyFailureExit = Invoke-DockerCompose @('exec','-T','db','psql','-X','-U','postgres','-d','public_booking_policy_missing_prerequisite','-v','ON_ERROR_STOP=1','-f','/workspace/supabase/migrations/20260930220000_public_booking_policy.sql') -AllowFailure
  if ($policyFailureExit -eq 0) { throw 'Public Booking Policy migration unexpectedly passed without cancellation_notice_hours.' }
  Invoke-SqlFile 'public_booking_policy_missing_prerequisite' '.phase2-test/phase2b/public-booking-policy-rollback-assertions.sql'
  Write-Output 'PASS Public Booking Policy fails closed and rolls back when its prerequisite is missing.'

  if ($TrainerApiIntegration) {
    Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/trainer-api-integration-setup.sql'
    $targetOutput = & docker --context $script:dockerContext compose @script:composeFileArguments -p $script:composeProject exec -T db psql -X -U postgres -d phase2b_test -At -v ON_ERROR_STOP=1 -c 'SELECT session_id::text FROM phase2_test.trainer_api_target'
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the synthetic trainer API target.' }
    $trainerApiSessionId = ($targetOutput | Out-String).Trim()
    if ($trainerApiSessionId -notmatch '^[0-9a-fA-F-]{36}$') { throw 'Synthetic trainer API target ID is invalid.' }

    $rateSecretBytes = New-Object byte[] 32
    $secureRandom = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $secureRandom.GetBytes($rateSecretBytes) } finally { $secureRandom.Dispose() }
    $env:PHASE2_E2E_RATE_LIMIT_SECRET = [BitConverter]::ToString($rateSecretBytes).Replace('-', '').ToLowerInvariant()
    $env:PHASE2_E2E_TRAINER_SESSION_ID = $trainerApiSessionId
    Invoke-DockerCompose @('--profile','trainer-api-e2e','run','--rm','--no-deps','trainer-api-e2e-runner')
    Write-Output 'PASS real barber and trainer HTTP booking/cancellation APIs (Next.js server inside the isolated Docker network) against isolated PostgreSQL over verified TLS.'
  }

  Write-Output 'PASS Phase 2A, Phase 2B, trainer sessions, RLS, fixture, DST and independent-session concurrency suite.'
} finally {
  if ($cleanupRequired -and $script:composeProject -match '^phase2-local-[a-f0-9]{12}$') {
    $cleanupExit = Invoke-DockerCompose @('down','--volumes','--remove-orphans') -AllowFailure
    if ($cleanupExit -ne 0) {
      Write-Warning "Disposable Docker cleanup failed for project $script:composeProject (exit $cleanupExit)."
    }
  }
  if ($runWorkDir -and (Test-Path -LiteralPath $runWorkDir -PathType Container)) {
    Remove-Item -LiteralPath $runWorkDir -Recurse -Force -ErrorAction SilentlyContinue
  }
  if ($TrainerApiIntegration) {
    foreach ($apiVariable in @('PHASE2_E2E_RATE_LIMIT_SECRET','PHASE2_E2E_TRAINER_SESSION_ID')) {
      Remove-Item -LiteralPath "Env:$apiVariable" -ErrorAction SilentlyContinue
    }
    if ($script:apiImageTag -match '^phase2-api-e2e-runner:[a-f0-9]{12}$') {
      & docker --context $script:dockerContext rmi -f $script:apiImageTag *> $null
    }
    if ($apiImageContext -and (Test-Path -LiteralPath $apiImageContext -PathType Container)) {
      Remove-Item -LiteralPath $apiImageContext -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  if ($null -eq $previousPhase2RunId) {
    Remove-Item Env:PHASE2_RUN_ID -ErrorAction SilentlyContinue
  } else {
    $env:PHASE2_RUN_ID = $previousPhase2RunId
  }
  if ($null -eq $previousComposeDisableEnvFile) {
    Remove-Item Env:COMPOSE_DISABLE_ENV_FILE -ErrorAction SilentlyContinue
  } else {
    $env:COMPOSE_DISABLE_ENV_FILE = $previousComposeDisableEnvFile
  }
  Pop-Location
}