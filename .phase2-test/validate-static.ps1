$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $PSScriptRoot 'docker-safety.ps1')
Push-Location $repoRoot
try {
  $errors = [Collections.Generic.List[string]]::new()
  $fixtureRoot = Join-Path $repoRoot 'docs/phase-2b/fixtures'
  $required = @(
    '.phase2-test/docker-compose.yml',
    '.phase2-test/docker-compose.api-e2e.yml',
    '.phase2-test/docker-safety.ps1',
    '.phase2-test/README.md',
    '.phase2-test/run-tests.ps1',
    '.phase2-test/phase2a/current-baseline.sql',
    '.phase2-test/phase2a/synthetic-baseline-data.sql',
    '.phase2-test/phase2a/transform-migration.ps1',
    '.phase2-test/phase2a/assertions.sql',
    '.phase2-test/phase2a/rollback-assertions.sql',
    '.phase2-test/phase2b/actors.sql',
    '.phase2-test/phase2b/precutover-role-fixture.sql',
    '.phase2-test/phase2b/assertions.sql',
    '.phase2-test/phase2b/fixture-loader.sql',
    '.phase2-test/phase2b/inherited-service-role-grant.sql',
    '.phase2-test/phase2b/rollback-privilege-drift-assertions.sql',
    '.phase2-test/phase2b/cleanup-inherited-service-role-grant.sql',
    '.phase2-test/phase2b/unreviewed-direct-writer-grant.sql',
    '.phase2-test/phase2b/rollback-direct-writer-assertions.sql',
    '.phase2-test/phase2b/cleanup-direct-writer-grant.sql',
    '.phase2-test/phase2b/unreviewed-authenticated-membership.sql',
    '.phase2-test/phase2b/rollback-authenticated-membership-assertions.sql',
    '.phase2-test/phase2b/cleanup-authenticated-membership.sql',
    '.phase2-test/phase2b/inherited-service-role-grant.sql',
    '.phase2-test/phase2b/concurrency-setup.sql',
    '.phase2-test/phase2b/trainer-concurrency-setup.sql',
    '.phase2-test/phase2b/trainer-api-integration-setup.sql',
    '.phase2-test/phase2b/public-booking-policy-baseline.sql',
    '.phase2-test/phase2b/public-booking-policy-hosted-grants.sql',
    '.phase2-test/phase2b/public-booking-policy-dependent-view.sql',
    '.phase2-test/phase2b/public-booking-policy-correction-rollback-assertions.sql',
    '.phase2-test/phase2b/public-booking-policy-missing-prerequisite.sql',
    '.phase2-test/phase2b/public-booking-policy-rollback-assertions.sql',
    '.phase2-test/phase2b/business-type-catalog-before.sql',
    '.phase2-test/phase2b/concurrency.ps1',
    '.phase2-test/phase2b/deadlock-reschedule.ps1',
    '.phase2-test/phase2b/deadlock-reschedule-setup.sql',
    '.phase2-test/phase2b/deadlock-reschedule-cleanup.sql',
    '.phase2-test/phase2b/deadlock-diagnostic-setup.sql',
    '.phase2-test/phase2b/deadlock-diagnostic-cleanup.sql',
    'app/api/bookings/route.js',
    'app/api/booking-management/route.js',
    'app/api/admin/businesses/route.js',
    'app/admin/page.jsx',
    'app/manage/page.js',
    'proxy.js',
    'lib/bookingDatabase.js',
    'lib/trustedClientIp.mjs',
    'lib/trustedClientIp.test.mjs',
    'lib/supabaseAdmin.js',
    'lib/platformAdmin.mjs',
    '.phase2-test/phase2b/dst-assertions.sql',
    'supabase/migrations/20261029120000_business_type.sql',
    'supabase/tests/business_type_modules.sql',
    'supabase/migrations/20261029160000_platform_admin_mvp.sql',
    'supabase/tests/platform_admin_mvp.sql',
    'supabase/tests/weekly_hours_owner.sql',
    'supabase/tests/weekly_hours_availability.sql',
    'supabase/migrations/20261030110000_trainer_sessions_mvp.sql',
    'supabase/migrations/20261030140000_trainer_series_listing.sql',
    'supabase/migrations/20261222000000_notifications_automation.sql',
    'supabase/tests/notifications_automation.sql',
    'supabase/migrations/20261223000000_wellness_business_type.sql',
    'supabase/migrations/20261225000000_whatsapp_cloud_infrastructure.sql',
    'supabase/tests/whatsapp_cloud_infrastructure.sql',
    'supabase/tests/wellness_business_type.sql',
    'supabase/migrations/20260930220000_public_booking_policy.sql',
    'supabase/migrations/20261029110000_public_booking_policy_catalog_correction.sql',
    'supabase/tests/public_booking_policy.sql',
    'supabase/tests/public_booking_policy_correction.sql',
    'supabase/tests/trainer_sessions_mvp.sql',
    'e2e/trainer-api.integration.spec.js',
    'playwright.api.config.js',
    'docs/phase-2b/README.md',
    'docs/phase-2b/fixtures/README.md',
    'docs/phase-2b/fixtures/synthetic-seed.sql',
    'docs/phase-2b/fixtures/EXPECTED-RESULTS.md',
    'docs/phase-2b/fixtures/actors.json',
    'docs/phase-2b/fixtures/businesses.json',
    'docs/phase-2b/fixtures/phone-normalization-vectors.json',
    'docs/phase-2b/fixtures/smart-fill-ranking.json'
  )
  foreach ($relative in $required) {
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot $relative) -PathType Leaf)) {
      $errors.Add("Missing required harness artifact: $relative")
    }
  }

  $scanFiles = @(
    Get-ChildItem -LiteralPath (Join-Path $repoRoot '.phase2-test') -File -Recurse |
      Where-Object {
        $_.FullName -notmatch '[\/]\.work[\/]'
      }
    Get-ChildItem -LiteralPath (Join-Path $repoRoot 'docs/phase-2b') -File -Recurse
    Get-ChildItem -LiteralPath (Join-Path $repoRoot 'e2e') -File -Recurse
    Get-Item -LiteralPath (Join-Path $repoRoot 'playwright.api.config.js')
  )
  $combined = ($scanFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
  $codeFiles = $scanFiles | Where-Object { $_.Extension -in @('.sql','.ps1','.json','.yml') }
  $codeCombined = ($codeFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"

  $phase2aSource = Get-Content -LiteralPath (Join-Path $repoRoot 'docs/phase-2a/proposed-migration.sql') -Raw
  $boundIds = @(
    [regex]::Match($phase2aSource, "VALUES\s*\(true,\s*'(?<id>[0-9a-fA-F-]{36})'::uuid").Groups['id'].Value,
    [regex]::Match($phase2aSource, "\('Appointment A',\s*'(?<id>[0-9a-fA-F-]{36})'::uuid").Groups['id'].Value,
    [regex]::Match($phase2aSource, "\('Appointment B',\s*'(?<id>[0-9a-fA-F-]{36})'::uuid").Groups['id'].Value
  )
  foreach ($boundId in $boundIds) {
    if ([string]::IsNullOrWhiteSpace($boundId) -or $combined.Contains($boundId)) {
      $errors.Add('Production-bound Phase 2A evidence UUID is missing or leaked into test artifacts.')
    }
  }

  $transformedPath = Join-Path ([IO.Path]::GetTempPath()) "phase2a-synthetic-$([guid]::NewGuid().ToString('N')).sql"
  try {
    & (Join-Path $repoRoot '.phase2-test/phase2a/transform-migration.ps1') `
      -SourcePath (Join-Path $repoRoot 'docs/phase-2a/proposed-migration.sql') `
      -OutputPath $transformedPath | Out-Null
    $transformedMigration = Get-Content -LiteralPath $transformedPath -Raw
    $sourceEvidencePattern = '(?s)INSERT INTO pg_temp\.phase2a_history_evidence\s*\(.*?\)\s*VALUES\s*(.*?true\))\s*;'
    $sourceEvidenceMatch = [regex]::Match($phase2aSource, $sourceEvidencePattern)
    $transformedEvidenceMatch = [regex]::Match($transformedMigration, $sourceEvidencePattern)
    if (-not $sourceEvidenceMatch.Success -or -not $transformedEvidenceMatch.Success -or
        $transformedMigration -notmatch 'synthetic phase2a fixture only' -or
        $transformedMigration -notmatch "TIMESTAMPTZ '2036-10-02" -or
        $transformedMigration -match 'Human-confirmed evidence applies ONLY|Verified bindings, not executed' -or
        $transformedMigration.Contains($sourceEvidenceMatch.Groups[1].Value.Trim())) {
      $errors.Add('Phase 2A test transformation must use synthetic history values, not copied production evidence.')
    }
    $sourceEvidenceTimes = [regex]::Matches($sourceEvidenceMatch.Groups[1].Value, "(?:TIMESTAMPTZ|TIMESTAMP)\s+'(?<value>[^']+)'")
    foreach ($sourceEvidenceTime in $sourceEvidenceTimes) {
      if ($transformedEvidenceMatch.Groups[1].Value.Contains($sourceEvidenceTime.Groups['value'].Value)) {
        $errors.Add('Phase 2A test transformation retained a source history timestamp.')
        break
      }
    }
    $sourceEvidenceReferences = [regex]::Matches($sourceEvidenceMatch.Groups[1].Value, ",\s*'(?<value>[^']+)'\s*,\s*true")
    foreach ($sourceEvidenceReference in $sourceEvidenceReferences) {
      if ($transformedEvidenceMatch.Groups[1].Value.Contains($sourceEvidenceReference.Groups['value'].Value)) {
        $errors.Add('Phase 2A test transformation retained a source evidence reference.')
        break
      }
    }
    foreach ($boundId in $boundIds) {
      if ($transformedMigration.Contains($boundId)) {
        $errors.Add('Phase 2A test transformation retained a production-bound UUID.')
      }
    }
  } catch {
    $errors.Add('Phase 2A synthetic transformation self-test failed.')
  } finally {
    if (Test-Path -LiteralPath $transformedPath) {
      Remove-Item -LiteralPath $transformedPath -Force
    }
  }

  if ($combined -match 'https?://[a-z0-9-]+\.supabase\.co') { $errors.Add('Production-like Supabase URL found in test artifacts.') }
  if ($combined -match '(?i)(service[_-]?role|supabase[_-]?key|secret)\s*[:=]\s*["''][A-Za-z0-9._-]{24,}') { $errors.Add('Credential-like value found in test artifacts.') }
  $databaseUrlMatches = [regex]::Matches($combined, '(?i)(postgres|postgresql)://[^\s"'']+')
  $loopbackScheme = 'postgresql' + '://'
  $unsafeDatabaseUrlMatches = @(
    foreach ($match in $databaseUrlMatches) {
      $value = $match.Value
      $approved = $value -match ('^' + [regex]::Escape($loopbackScheme) + 'booking_api@localhost:5432/phase2b_test\?sslmode=verify-full/?$')
      if (-not $approved) {
        $approved = $value -match ('^' + [regex]::Escape($loopbackScheme) + 'booking_api:[^@]+@127\.0\.0\.1:55422/postgres\?sslmode=verify-full/?$')
      }
      if (-not $approved) {
        $match.Value
      }
    }
  )
  if ($unsafeDatabaseUrlMatches.Count -gt 0) { $errors.Add('Remote database URL found in test artifacts.') }
  if ($combined -match '-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----') { $errors.Add('Private key material found in test artifacts.') }
  if ($codeCombined -match '(?i)UTC\s*[+-]\s*[23]\b|[+-]0[23]:00\b') { $errors.Add('Hardcoded Jerusalem UTC offset found in test code/fixtures.') }

  $compose = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/docker-compose.yml') -Raw
  if ($compose -notmatch 'image:\s*postgres:17\.6-bookworm' -or
      $compose -notmatch 'network_mode:\s*none' -or
      $compose -match '(?m)^\s*ports\s*:' -or
      $compose -notmatch '(?m)^\s*-\s+\.\./supabase:/workspace/supabase:ro\s*$' -or
      $compose -notmatch '(?m)^\s*-\s+\.\./docs:/workspace/docs:ro\s*$' -or
      $compose -notmatch '(?m)^\s*-\s+\./:/workspace/\.phase2-test:ro\s*$') {
    $errors.Add('Docker configuration must use PostgreSQL 17.6, no network/ports, and read-only mounts for every SQL source.')
  }
  $apiCompose = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/docker-compose.api-e2e.yml') -Raw
  if ($apiCompose -notmatch 'network_mode:\s*!reset null' -or
      $apiCompose -notmatch 'internal:\s*true' -or
      $apiCompose -match '(?m)^\s*ports\s*:' -or
      $apiCompose -notmatch 'network_mode:\s*service:db' -or
      $apiCompose -match '(?i)\.env' -or
      $apiCompose -notmatch 'network_mode:\s*none' -or
      $apiCompose -notmatch 'ssl=on' -or
      $apiCompose -notmatch 'subjectAltName=DNS:localhost,IP:127\.0\.0\.1') {
    $errors.Add('API integration profile must be internal-only with no published ports, run the app in the DB network namespace, mount no env files, be TLS-enabled, and keep its TLS initializer networkless.')
  }

  $baseline = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2a/current-baseline.sql') -Raw
  if ($baseline -match 'slot_interval_minutes|duration_minutes_snapshot|is_active|appointments_no_overlap|phase2a_appointment_write_barrier') {
    $errors.Add('CURRENT BASELINE contains Phase 2A/2B state; migrations would not be tested independently.')
  }

  $phase2aStatus = & git status --porcelain -- docs/phase-2a
  if ($LASTEXITCODE -ne 0 -or $phase2aStatus) { $errors.Add('Phase 2A production-bound artifacts are modified; refusing static pass.') }

  $seed = Get-Content -LiteralPath (Join-Path $fixtureRoot 'synthetic-seed.sql') -Raw
  $oracle = Get-Content -LiteralPath (Join-Path $fixtureRoot 'EXPECTED-RESULTS.md') -Raw
  $rankingPath = Join-Path $fixtureRoot 'smart-fill-ranking.json'
  $actorsPath = Join-Path $fixtureRoot 'actors.json'
  $businessesPath = Join-Path $fixtureRoot 'businesses.json'
  $phonesPath = Join-Path $fixtureRoot 'phone-normalization-vectors.json'
  $ranking = Get-Content -LiteralPath $rankingPath -Raw | ConvertFrom-Json
  $actors = Get-Content -LiteralPath $actorsPath -Raw | ConvertFrom-Json
  $businesses = Get-Content -LiteralPath $businessesPath -Raw | ConvertFrom-Json
  $phoneVectors = Get-Content -LiteralPath $phonesPath -Raw | ConvertFrom-Json

  $patternStart = $seed.IndexOf('INSERT INTO phase2b_fixture_patterns VALUES')
  $patternEnd = $seed.IndexOf(';', $patternStart)
  if ($patternStart -lt 0 -or $patternEnd -le $patternStart) {
    $errors.Add('Could not statically parse deterministic customer history patterns.')
  } else {
    $patternBlock = $seed.Substring($patternStart, $patternEnd - $patternStart)
    $patternMatches = [regex]::Matches($patternBlock, "\('(?:A|B)\d{2}','(?:A|B)_[A-Z0-9_]+','\d{4}-\d{2}-\d{2}',\d+,([0-9]+),'[^']+','(completed|cancelled|no_show)'")
    $historyCounts = @{ completed = 4; cancelled = 0; no_show = 0 }
    $generatedHistory = 0
    foreach ($match in $patternMatches) {
      $count = [int]$match.Groups[1].Value
      $generatedHistory += $count
      $historyCounts[$match.Groups[2].Value] += $count
    }
    $historyCounts.no_show += 1 # One explicit A05 no_show row in extra_history.
    if ($generatedHistory + 5 -ne 103 -or
        $historyCounts.completed -ne 99 -or
        $historyCounts.cancelled -ne 3 -or
        $historyCounts.no_show -ne 1) {
      $errors.Add("Synthetic history count/status mismatch: generated=$generatedHistory, statuses=$($historyCounts | ConvertTo-Json -Compress).")
    }
  }

  if ([regex]::Matches($seed, "\('f2b20001-").Count -ne 7) { $errors.Add('Expected exactly seven deterministic booking-engine scenario rows.') }
  if ([regex]::Matches($oracle, '\*\*TC-\d{2}').Count -ne 51) { $errors.Add('Expected exactly 51 documented scenario cases.') }
    if ($seed -notmatch "lpad\(to_hex\(n\), 12, '0'\).*::uuid" -or
      $seed -notmatch "UNIQUE \(business_key, customer_phone\)" -or
      $seed -notmatch "CASE WHEN n = 1 THEN '\+972500000001'") {
    $errors.Add('Same-phone cross-business fixture or tenant-scoped customer key is missing.')
  }
  if ($seed -notmatch 'INSERT INTO public\.appointments\s+\(id, profile_id, service_id, customer_id, customer_name, customer_phone') {
    $errors.Add('Synthetic appointment inserts do not include customer_id and booking-time snapshots.')
  }
  if ($businesses.businesses.Count -ne 2 -or
      @($businesses.businesses | Where-Object { $_.category -eq 'barber' }).Count -ne 1 -or
      @($businesses.businesses | Where-Object { $_.category -eq 'nail_technician' }).Count -ne 1) {
    $errors.Add('Synthetic business category metadata is incomplete.')
  }
  if ($actors.actors.Count -ne 3 -or
      @($actors.actors | Where-Object { $_.key -eq 'PLATFORM_ADMIN' }).Count -ne 1 -or
      @($actors.actors | Where-Object { $_.key -eq 'OWNER_A' }).Count -ne 1 -or
      @($actors.actors | Where-Object { $_.key -eq 'OWNER_B' }).Count -ne 1) {
    $errors.Add('Synthetic actor manifest is incomplete.')
  }
  if ($phoneVectors.outboundDeliveryEnabled -ne $false -or
      $phoneVectors.validIsraeliMobileInputs.Count -ne 4 -or
      @($phoneVectors.validIsraeliMobileInputs | Where-Object { $_.expectedE164 -ne '+972500000001' }).Count -ne 0) {
    $errors.Add('Synthetic phone normalization vectors are not safe/deterministic.')
  }
  if ($ranking.implemented -ne $false -or
      $ranking.scoringVersion -ne 'smart-fill-deterministic-v1' -or
      $ranking.expectedCandidates.Count -ne 10) {
    $errors.Add('Smart Fill fixture must remain a deterministic oracle only, not an implementation.')
  }

  $concurrency = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/concurrency.ps1') -Raw
  $deadlockRegression = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/deadlock-reschedule.ps1') -Raw
  $runnerContent = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/run-tests.ps1') -Raw
  if ($runnerContent -notmatch 'phase2b/deadlock-reschedule\.ps1' -or
      $deadlockRegression -notmatch 'pg_blocking_pids' -or
      $deadlockRegression -notmatch 'reschedule_test_sqlstate=40P01' -or
      $deadlockRegression -notmatch 'deadlock-reschedule-cleanup\.sql') {
    $errors.Add('The guarded runner must execute the deterministic deadlock regression and preserve SQLSTATE diagnostics and cleanup.')
  }
    if ([regex]::Matches($concurrency, 'Start-Worker\s+''[AB]''').Count -ne 2 -or
      $concurrency -notmatch 'pg_stat_activity' -or
      $concurrency -notmatch '\$waiting\s+-eq\s+2' -or
      $concurrency -notmatch 'phase2_test\.wait_for_release' -or
      $concurrency -notmatch 'application_name IN') {
    $errors.Add('Concurrency test does not use two independent gated sessions.')
  }
  $runner = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/run-tests.ps1') -Raw
  $trainerMigration = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/migrations/20261030110000_trainer_sessions_mvp.sql') -Raw
  $trainerSeriesListingMigration = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/migrations/20261030140000_trainer_series_listing.sql') -Raw
  $trainerTest = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/tests/trainer_sessions_mvp.sql') -Raw
  $weeklyHoursOwnerTest = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/tests/weekly_hours_owner.sql') -Raw
  $weeklyHoursAvailabilityTest = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/tests/weekly_hours_availability.sql') -Raw
  $trainerContract = Get-Content -LiteralPath (Join-Path $repoRoot 'docs/phase-2b/README.md') -Raw
  $trainerConcurrencySetup = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/trainer-concurrency-setup.sql') -Raw
  $concurrencySetup = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/concurrency-setup.sql') -Raw
  $trainerApiSetup = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/trainer-api-integration-setup.sql') -Raw
  $phase2bAssertions = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/assertions.sql') -Raw
  $seriesListingMigrationRunIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261030140000_trainer_series_listing.sql'")
  $trainerRegressionRunIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' 'supabase/tests/trainer_sessions_mvp.sql'")
  $weeklyHoursOwnerRunIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' 'supabase/tests/weekly_hours_owner.sql'")
  $weeklyHoursAvailabilityRunIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' 'supabase/tests/weekly_hours_availability.sql'")
  $platformAdminMigrationRunIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261029160000_platform_admin_mvp.sql'")
  if ($weeklyHoursOwnerTest -notmatch 'SET LOCAL ROLE authenticated' -or
      $weeklyHoursOwnerTest -notmatch 'SET LOCAL ROLE anon' -or
      $weeklyHoursOwnerTest -notmatch 'check_violation' -or
      $weeklyHoursOwnerTest -notmatch 'another tenant weekly_hours' -or
      $weeklyHoursAvailabilityTest -notmatch 'public_available_slots' -or
      $weeklyHoursAvailabilityTest -notmatch 'persist across database connections' -or
      $weeklyHoursAvailabilityTest -notmatch 'restore the synthetic baseline schedule' -or
      $weeklyHoursOwnerRunIndex -le $platformAdminMigrationRunIndex -or
      $weeklyHoursAvailabilityRunIndex -le $weeklyHoursOwnerRunIndex) {
    $errors.Add('Weekly-hours RLS, invalid-schedule, persistence, or public-availability tests are missing or incorrectly ordered.')
  }
  $dateDependentConcurrency = $concurrency + "`n" + $concurrencySetup + "`n" + $trainerConcurrencySetup
  if ($dateDependentConcurrency -match "(?i)\b(?:DATE|TIMESTAMP)\s+'\d{4}-\d{2}-\d{2}" -or
      $concurrency -notmatch '\$raceDateSql\s*=\s*''\(CURRENT_DATE \+ CASE WHEN EXTRACT\(DOW FROM CURRENT_DATE\)::integer = 1 THEN 7 ELSE \(8 - EXTRACT\(DOW FROM CURRENT_DATE\)::integer\) % 7 END\)''' -or
      $concurrencySetup -notmatch 'f2b20001-0000-4000-8000-000000000003' -or
      $concurrencySetup -notmatch 'CURRENT_DATE \+ CASE WHEN EXTRACT\(DOW FROM CURRENT_DATE\)::integer = 1 THEN 7 ELSE \(8 - EXTRACT\(DOW FROM CURRENT_DATE\)::integer\) % 7 END' -or
      $concurrencySetup -notmatch 'future_reschedule_fixture_assertion' -or
      $concurrencySetup -notmatch 'start_time\s*>\s*pg_catalog\.clock_timestamp\(\)' -or
      $concurrencySetup -notmatch 'EXTRACT\(DOW FROM start_time AT TIME ZONE ''Asia/Jerusalem''\) = 1') {
    $errors.Add('Concurrency fixtures must use deterministic future-relative dates and prepare/assert the future reschedule target.')
  }
  if ($concurrency -notmatch 'trainer-last-seat' -or
      $concurrency -notmatch 'trainer-capacity-vs-booking' -or
      $concurrency -notmatch 'SESSION_FULL' -or
      $concurrency -notmatch 'trainer_owner_set_capacity' -or
      -not $concurrency.Contains('$dockerPrefix = @(''--context'',$DockerContext,''compose''') -or
      -not $concurrency.Contains('$args = @(''--context'',$DockerContext,''compose''') -or
      $trainerMigration -notmatch 'trainer_owner_cancel_series' -or
      $trainerSeriesListingMigration -notmatch 'CREATE FUNCTION public\.trainer_owner_list_series\(\)' -or
      $trainerSeriesListingMigration -notmatch 'v_profile_id uuid := (?:auth\.uid\(\)|phase2_private\.current_auth_uid\(\))' -or
      $trainerSeriesListingMigration -notmatch 'WHERE series\.profile_id = v_profile_id' -or
      $trainerSeriesListingMigration -notmatch 'GRANT EXECUTE ON FUNCTION public\.trainer_owner_list_series\(\) TO authenticated' -or
      $trainerSeriesListingMigration -notmatch 'REVOKE ALL ON FUNCTION public\.trainer_owner_list_series\(\)\s+FROM PUBLIC, anon, authenticated, booking_api, service_role' -or
      $seriesListingMigrationRunIndex -lt 0 -or $trainerRegressionRunIndex -lt 0 -or
      $seriesListingMigrationRunIndex -ge $trainerRegressionRunIndex -or
      $trainerTest -notmatch 'trainer_owner_list_series\(\)' -or
      $trainerTest -notmatch 'another tenant series' -or
      $trainerConcurrencySetup -notmatch 'coordinator_acl_assertion' -or
      $trainerConcurrencySetup -notmatch "has_table_privilege\(\s*'booking_api'.*trainer_concurrency_target" -or
      $trainerConcurrencySetup -notmatch 'set_config\(\s*''phase2_test\.trainer_last_seat_session_id''' -or
      $trainerConcurrencySetup -notmatch 'set_config\(\s*''phase2_test\.trainer_capacity_race_session_id''' -or
      $trainerConcurrencySetup -match '(?s)SET ROLE booking_api.*FROM\s+phase2_test\.trainer_concurrency_target' -or
      $phase2bAssertions -notmatch 'owner_transition_states' -or
      $phase2bAssertions -notmatch 'owner_b_cross_tenant_mutations' -or
      $phase2bAssertions -notmatch 'owner_a_cross_tenant_reschedule' -or
      $phase2bAssertions -notmatch 'INVALID_STATUS_TRANSITION' -or
      $phase2bAssertions -notmatch 'result_code <> ''UNAUTHORIZED''' -or
      $trainerContract -notmatch 'attended registrations consume capacity') {
    $errors.Add('Trainer capacity race cases or verified Docker context pinning are missing from the concurrency runner.')
  }
  $dockerSafety = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/docker-safety.ps1') -Raw
  $previousComposeFile = $env:COMPOSE_FILE
  $previousComposeDisableEnvFile = $env:COMPOSE_DISABLE_ENV_FILE
  try {
    $env:COMPOSE_FILE = 'untrusted-compose.yml'
    $composeOverrideRejected = $false
    try { Initialize-Phase2ComposeEnvironment } catch { $composeOverrideRejected = $true }
    if (-not $composeOverrideRejected) {
      $errors.Add('Compose safety helper accepted an external COMPOSE_FILE override.')
    }

    Remove-Item Env:COMPOSE_FILE -ErrorAction SilentlyContinue
    Initialize-Phase2ComposeEnvironment
    if ($env:COMPOSE_DISABLE_ENV_FILE -cne '1') {
      $errors.Add('Compose safety helper did not disable automatic .env loading.')
    }

    $remoteContextRejected = $false
    try { Assert-Phase2LocalDockerContext 'remote-via-local-pipe' } catch {
      $remoteContextRejected = $true
    }
    if (-not $remoteContextRejected) {
      $errors.Add('Docker safety helper accepted an unrecognized context name.')
    }
  } finally {
    if ($null -eq $previousComposeFile) {
      Remove-Item Env:COMPOSE_FILE -ErrorAction SilentlyContinue
    } else {
      $env:COMPOSE_FILE = $previousComposeFile
    }
    if ($null -eq $previousComposeDisableEnvFile) {
      Remove-Item Env:COMPOSE_DISABLE_ENV_FILE -ErrorAction SilentlyContinue
    } else {
      $env:COMPOSE_DISABLE_ENV_FILE = $previousComposeDisableEnvFile
    }
  }
  $dockerEndpointOverrideNames = @('DOCKER_HOST','DOCKER_CONTEXT','DOCKER_TLS','DOCKER_TLS_VERIFY','DOCKER_CERT_PATH')
  $missingDockerEndpointGuards = @(
    foreach ($name in $dockerEndpointOverrideNames) {
      if (-not $runner.Contains("'$name'")) { $name }
    }
  )
  $overrideGuardIndex = $runner.IndexOf('if ($activeDockerEndpointOverrides.Count -gt 0)')
  $contextShowIndex = $runner.IndexOf('$dockerContextOutput = & docker context show')
  $localEndpointCheckIndex = $runner.IndexOf('Assert-Phase2LocalDockerContext $dockerContext')
  $verifiedContextIndex = $runner.IndexOf('$script:dockerContext = $dockerContext')
  $composeInitIndex = $runner.IndexOf('Initialize-Phase2ComposeEnvironment')
  $composeCheckIndex = $runner.IndexOf('Assert-Phase2ComposeEnvironment')
  $firstComposeIndex = $runner.IndexOf('$apiConfigOutput = & docker --context $script:dockerContext compose')
  if ($runner -notmatch 'phase2-local-\[a-f0-9\]\{12\}' -or
      $missingDockerEndpointGuards.Count -gt 0 -or
      -not $runner.Contains('[Environment]::GetEnvironmentVariable($name)') -or
      $dockerSafety -notmatch 'desktop-linux' -or
      $dockerSafety -notmatch 'dockerDesktopLinuxEngine' -or
      $dockerSafety -notmatch 'docker_engine' -or
      $dockerSafety -notmatch 'info --format' -or
      $dockerSafety -notmatch 'COMPOSE_DISABLE_ENV_FILE' -or
      $dockerSafety -notmatch '\^COMPOSE_' -or
      -not $runner.Contains('. (Join-Path $PSScriptRoot ''docker-safety.ps1'')') -or
      $overrideGuardIndex -lt 0 -or $contextShowIndex -lt 0 -or
      $localEndpointCheckIndex -lt 0 -or $verifiedContextIndex -lt 0 -or
      $composeInitIndex -lt 0 -or $composeCheckIndex -lt 0 -or $firstComposeIndex -lt 0 -or
      -not ($overrideGuardIndex -lt $contextShowIndex -and
            $contextShowIndex -lt $localEndpointCheckIndex -and
        $composeInitIndex -lt $contextShowIndex -and
        $localEndpointCheckIndex -lt $verifiedContextIndex -and
        $composeCheckIndex -lt $firstComposeIndex -and
            $verifiedContextIndex -lt $firstComposeIndex) -or
      -not $runner.Contains('& docker --context $script:dockerContext compose') -or
      $runner.Contains('& docker compose') -or
      $runner -notmatch 'down.*--volumes.*--remove-orphans' -or
      $runner -notmatch 'phase2bMigration' -or
      $runner -match '\.work/phase2a-migration-synthetic\.sql') {
    $errors.Add('One-command runner is missing strict local Docker endpoint, Compose environment-file, or destructive-action guards.')
  }
  if ($runner -notmatch 'TrainerApiIntegration' -or
      $runner -notmatch 'trainer-api-e2e' -or
      $runner -notmatch 'trainer-api-integration-setup\.sql' -or
      $runner -notmatch 'trainer-api-e2e-runner' -or
      (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'api-e2e/run-in-container.sh') -Raw) -notmatch 'npm run test:trainer-api-e2e' -or
      $trainerApiSetup -notmatch 'CURRENT_DATE \+ 20' -or
      $trainerApiSetup -match 'CURRENT_DATE \+ (14|15)') {
    $errors.Add('Guarded runner is missing the opt-in isolated real trainer API integration flow.')
  }
  $trainerApiTest = Get-Content -LiteralPath (Join-Path $repoRoot 'e2e/trainer-api.integration.spec.js') -Raw
  if ($trainerApiTest -match 'page\.route\(' -or
      $trainerApiTest -notmatch '/api/trainer/bookings' -or
      $trainerApiTest -notmatch '/api/trainer/registration-management' -or
      $trainerApiTest -notmatch 'SESSION_FULL' -or
      $trainerApiTest -notmatch 'CANCELLED' -or
      $trainerApiTest -notmatch 'SESSION_UNAVAILABLE') {
    $errors.Add('Trainer API integration coverage must use real HTTP responses for booking, tenant rejection, capacity, and cancellation.')
  }
  if ([regex]::Matches($runner, '\$transformedRelativePath').Count -lt 7) {
    $errors.Add('All Phase 2A success and expected-failure cases must use the run-scoped synthetic migration.')
  }
  $catalogSnapshotIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' '.phase2-test/phase2b/business-type-catalog-before.sql'")
  $businessTypeMigrationIndex = $runner.IndexOf("Invoke-SqlFile 'phase2b_test' 'supabase/migrations/20261029120000_business_type.sql'")
  $businessTypeTest = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/tests/business_type_modules.sql') -Raw
  if ($catalogSnapshotIndex -lt 0 -or $businessTypeMigrationIndex -lt 0 -or
      $catalogSnapshotIndex -ge $businessTypeMigrationIndex -or
      $businessTypeTest -notmatch 'business_type_catalog_before_shape' -or
      $businessTypeTest -notmatch 'EXCEPT ALL') {
    $errors.Add('Barber catalog compatibility regression must snapshot exact result shape/data before the business-type migration and compare afterward.')
  }
  $executorMembershipMigrations = @(
    (Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/migrations/20261029120000_business_type.sql') -Raw),
    (Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/migrations/20261029160000_platform_admin_mvp.sql') -Raw),
    (Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/migrations/20261030110000_trainer_sessions_mvp.sql') -Raw)
  )
  $executorMembershipRegression = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/tests/business_type_modules.sql') -Raw
  $superuserRoleProbe = "pg_has_role\s*\(\s*'postgres'\s*,\s*'booking_executor'\s*,\s*'SET'\s*\)"
  if (@($executorMembershipMigrations | Where-Object { $_ -match $superuserRoleProbe }).Count -gt 0 -or
      $executorMembershipRegression -match $superuserRoleProbe -or
      @($executorMembershipMigrations | Where-Object { $_ -notmatch 'pg_catalog\.pg_auth_members' }).Count -gt 0 -or
      $executorMembershipRegression -notmatch 'pg_catalog\.pg_auth_members') {
    $errors.Add('Executor membership checks must inspect actual pg_auth_members grants, not superuser pg_has_role capability.')
  }

  $phase2bMigration = Join-Path $repoRoot 'docs/phase-2b/proposed-migration.sql'
  if (Test-Path -LiteralPath $phase2bMigration) {
    $migration = Get-Content -LiteralPath $phase2bMigration -Raw
    if ($migration -notmatch 'CREATE FUNCTION public\.booking_create\(\s*p_slug text,\s*p_service_id uuid,\s*p_local_date date,\s*p_local_start time without time zone,\s*p_customer_name text,\s*p_normalized_phone text,\s*p_cancellation_token_hash text' -or
      $migration -notmatch 'CREATE FUNCTION public\.owner_create_appointment\(\s*p_service_id uuid,\s*p_local_date date,\s*p_local_start time without time zone,\s*p_customer_name text,\s*p_normalized_phone text,\s*p_cancellation_token_hash text' -or
        $migration -notmatch 'CREATE FUNCTION public\.owner_reschedule_appointment\(\s*p_appointment_id uuid,\s*p_service_id uuid,\s*p_local_date date,\s*p_local_start time without time zone') {
      $errors.Add('Phase 2B public/owner mutation APIs must preserve Jerusalem local labels for DST validation and owner creation.')
    }
    if ($migration -notmatch 'CREATE ROLE booking_api\s+LOGIN NOINHERIT' -or
        $migration -notmatch 'GRANT EXECUTE ON FUNCTION public\.booking_create\([^;]+TO booking_api' -or
        $migration -notmatch 'REVOKE ALL PRIVILEGES ON TABLE public\.appointments FROM service_role') {
      $errors.Add('Phase 2B booking_api role must be server-only, function-only, and revoke direct service_role appointment access.')
    }
    if ($migration -notmatch 'appointments_profile_customer_fkey' -or
        $migration -notmatch 'customers_profile_id_normalized_phone_key' -or
        $migration -notmatch 'price_snapshot' -or
        $migration -notmatch 'DROP TRIGGER phase2a_appointment_write_barrier') {
      $errors.Add('Phase 2B customer/price schema or atomic barrier replacement is incomplete.')
    }
    if ($migration -notmatch 'GRANT EXECUTE ON FUNCTION public\.owner_create_appointment\([^;]+TO authenticated' -or
        $migration -notmatch 'REVOKE ALL ON FUNCTION public\.owner_create_appointment\([^;]+FROM PUBLIC, anon, authenticated, booking_api' -or
        $migration -notmatch 'owner_create_appointment\(uuid,date,time without time zone,text,text,text\)') {
      $errors.Add('Phase 2B owner booking API is missing its authenticated-only grant/revoke contract.')
    }
    if ($migration -notmatch 'cancellation_notice_hours integer NOT NULL DEFAULT 24' -or
      $migration -notmatch 'appointment_cancellation_tokens' -or
      $migration -notmatch 'expires_at timestamptz NOT NULL' -or
      $migration -notmatch 'cancelled_by=''customer''' -or
        $migration -notmatch 'appointments_cancellation_metadata_check' -or
        $migration -notmatch 'CREATE FUNCTION public\.customer_cancel_appointment\(' -or
      $migration -notmatch 'CREATE FUNCTION public\.customer_appointment_management\(' -or
        $migration -notmatch 'CANCELLATION_WINDOW_CLOSED') {
      $errors.Add('Phase 2B cancellation cutoff, audit fields, token storage, or atomic cancellation API is incomplete.')
    }
    if ($migration -notmatch 'GRANT EXECUTE ON FUNCTION public\.booking_create\([^;]+TO booking_api' -or
      $migration -notmatch 'GRANT EXECUTE ON FUNCTION public\.customer_appointment_management\(text\) TO booking_api' -or
      $migration -notmatch 'GRANT EXECUTE ON FUNCTION public\.customer_cancel_appointment\(text,text\) TO booking_api' -or
        $migration -notmatch 'REVOKE ALL ON FUNCTION public\.customer_cancel_appointment\(text,text\)\s+FROM PUBLIC, anon, authenticated, booking_api' -or
        $migration -notmatch 'cancelled_at=v_now') {
      $errors.Add('Phase 2B customer cancellation audit fields and server-only RPC grants are incomplete.')
    }
    if ($migration -notmatch 'CREATE TABLE phase2_private\.pilot_control' -or
        $migration -notmatch 'writes_enabled boolean NOT NULL DEFAULT false' -or
        $migration -notmatch 'phase2b_pilot_write_gate_appointments' -or
        $migration -notmatch 'CREATE FUNCTION public\.consume_booking_rate_limit' -or
        $migration -notmatch 'RATE_LIMITED') {
      $errors.Add('Phase 2B default-closed pilot gate or persistent booking rate limiter is incomplete.')
    }
    if ($migration -notmatch 'effective_role_privilege_audit' -or
        $migration -notmatch 'WITH RECURSIVE role_paths' -or
        $migration -notmatch 'unexpected effective appointment/customer table or column privilege' -or
        $migration -notmatch 'can assume privilege-bearing role') {
      $errors.Add('Phase 2B migration is missing its fail-closed effective ACL/role-membership audit.')
    }
    if ($migration -notmatch "price = 'NaN'::numeric" -or
        $migration -notmatch "price = 'Infinity'::numeric" -or
        $migration -notmatch "price = '-Infinity'::numeric" -or
        $migration -notmatch "price_snapshot <> 'NaN'::numeric" -or
        $migration -notmatch 'services_price_finite_nonnegative') {
      $errors.Add('Phase 2B migration is missing non-finite/negative price protection.')
    }
    if ($migration -notmatch "tstzrange\(a\.start_time, a\.end_time, '\[\)'\)\s*&&\s*pg_catalog\.tstzrange\(p_start_at, v_end_at, '\[\)'\)" -or
        $migration -notmatch "a\.status <> 'cancelled'") {
      $errors.Add('Phase 2B advisory overlap scan is not aligned with the half-open GiST exclusion range/status predicate.')
    }

    $serverContract = Get-Content -LiteralPath (Join-Path $repoRoot 'docs/phase-2b/README.md') -Raw
    if ($serverContract -notmatch '(?i)timing' -or
      $serverContract -notmatch '(?i)rate limit' -or
      $serverContract -notmatch '(?i)identical public status') {
      $errors.Add('Phase 2B server contract does not document the phone-existence timing risk and route mitigation.')
    }

    $runner = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/run-tests.ps1') -Raw
    if ($runner -notmatch "-d','phase2b_privilege_drift'.*cleanup-inherited-service-role-grant\.sql" -or
        $runner -notmatch 'phase2b_custom_role_drift' -or
        $runner -notmatch 'phase2b_membership_drift') {
      $errors.Add('Phase 2B role-drift harness cleanup/database selection is incomplete.')
    }
    if ($runner -notmatch 'trainer-last-seat' -or
        $runner -notmatch 'trainer-capacity-vs-booking' -or
        $runner -notmatch 'trainer_sessions_mvp\.sql' -or
      $runner -notmatch 'trainer_series_listing\.sql' -or
        $runner -notmatch 'trainer-concurrency-setup\.sql') {
      $errors.Add('Trainer SQL security and independent-session concurrency tests are not wired into the isolated runner.')
    }
    $priceAssertions = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/assertions.sql') -Raw
    if ($priceAssertions -notmatch "'NaN'::numeric" -or
        $priceAssertions -notmatch "'Infinity'::numeric" -or
        $priceAssertions -notmatch "'-Infinity'::numeric" -or
        $priceAssertions -notmatch 'price assertion failed') {
      $errors.Add('Isolated Phase 2B assertions do not cover negative and non-finite prices.')
    }
    if ($priceAssertions -notmatch 'owner_create_appointment' -or
        $priceAssertions -notmatch 'Phase 2B owner booking assertion failed') {
      $errors.Add('Isolated Phase 2B assertions do not cover authenticated owner appointment creation.')
    }
    if ($priceAssertions -notmatch 'customer_cancel_appointment' -or
        $priceAssertions -notmatch 'CANCELLATION_WINDOW_CLOSED' -or
      $priceAssertions -notmatch "cancelled_by='customer'" -or
      $priceAssertions -notmatch 'cancelled_at IS NOT NULL') {
      $errors.Add('Isolated Phase 2B assertions do not cover customer cancellation cutoff and audit state.')
    }
    if ($priceAssertions -notmatch 'booking_rate_limit_assertion' -or
        $priceAssertions -notmatch 'RATE_LIMITED') {
      $errors.Add('Isolated Phase 2B assertions do not cover the booking API rate limit.')
    }
    $bookingRoute = Get-Content -LiteralPath (Join-Path $repoRoot 'app/api/bookings/route.js') -Raw
    $managementRoute = Get-Content -LiteralPath (Join-Path $repoRoot 'app/api/booking-management/route.js') -Raw
    $bookingDatabase = Get-Content -LiteralPath (Join-Path $repoRoot 'lib/bookingDatabase.js') -Raw
    $trustedClientIp = Get-Content -LiteralPath (Join-Path $repoRoot 'lib/trustedClientIp.mjs') -Raw
    $trustedClientIpTest = Get-Content -LiteralPath (Join-Path $repoRoot 'lib/trustedClientIp.test.mjs') -Raw
    $trainerBookingRoute = Get-Content -LiteralPath (Join-Path $repoRoot 'app/api/trainer/bookings/route.js') -Raw
    $publicBookingPage = Get-Content -LiteralPath (Join-Path $repoRoot 'app/[slug]/page.js') -Raw
    $pilotProxy = Get-Content -LiteralPath (Join-Path $repoRoot 'proxy.js') -Raw
    if ($bookingDatabase -notmatch 'BOOKING_DATABASE_URL' -or
        $bookingDatabase -notmatch "current_user" -or
        $bookingDatabase -notmatch 'booking_api' -or
        $bookingDatabase -notmatch 'rejectUnauthorized:\s*true' -or
        $bookingRoute -notmatch 'booking_create' -or
        $bookingRoute -notmatch 'libphonenumber-js' -or
        $bookingRoute -notmatch 'randomBytes\(32\)' -or
        $bookingRoute -notmatch 'BOOKING_RATE_LIMIT_SECRET' -or
        $bookingRoute -notmatch 'createHmac' -or
        $bookingRoute -notmatch 'consume_booking_rate_limit' -or
        $bookingRoute -notmatch 'getTrustedClientIp' -or
        $bookingRoute -notmatch "process\.env\.VERCEL === '1'" -or
        $trainerBookingRoute -notmatch 'getTrustedClientIp' -or
        $trainerBookingRoute -notmatch "process\.env\.VERCEL === '1'" -or
        $trustedClientIp -notmatch "headers\.get\('x-forwarded-for'\)" -or
        $trustedClientIp -notmatch 'isIP\(address\)' -or
        $trustedClientIpTest -notmatch 'fails closed outside a verified Vercel runtime' -or
        $trustedClientIpTest -notmatch 'accepts Vercel forwarded client IP' -or
        $bookingRoute -notmatch 'PILOT_MAINTENANCE_MODE' -or
        $managementRoute -notmatch 'customer_cancel_appointment' -or
      $managementRoute -notmatch 'createHash\(' -or
      $publicBookingPage -notmatch "fetch\('/api/bookings'" -or
      $publicBookingPage -notmatch "rpc\('public_available_slots'" -or
        $publicBookingPage -match "from\('appointments'\)" -or
        $pilotProxy -notmatch 'PILOT_MAINTENANCE_MODE' -or
        $pilotProxy -notmatch 'status: 503') {
      $errors.Add('Customer booking/management routes must use the server database role and random token hashing.')
    }
    $adminRoute = Get-Content -LiteralPath (Join-Path $repoRoot 'app/api/admin/businesses/route.js') -Raw
    $adminClient = Get-Content -LiteralPath (Join-Path $repoRoot 'lib/supabaseAdmin.js') -Raw
    $adminPage = Get-Content -LiteralPath (Join-Path $repoRoot 'app/admin/page.jsx') -Raw
    $adminMigration = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/migrations/20261029160000_platform_admin_mvp.sql') -Raw
    $adminTest = Get-Content -LiteralPath (Join-Path $repoRoot 'supabase/tests/platform_admin_mvp.sql') -Raw
    if ($adminRoute -notmatch 'auth\.getUser\(match\[1\]\)' -or
        $adminRoute -notmatch "rpc\('platform_admin_check'\)" -or
        $adminRoute -notmatch 'platform_admin_create_business' -or
        $adminRoute -notmatch 'inviteUserByEmail' -or
        $adminRoute -notmatch 'getUserById' -or
        $adminRoute -notmatch 'invitationSent' -or
        $adminRoute -notmatch 'APP_BASE_URL' -or
        $adminClient -notmatch "import 'server-only'" -or
        $adminClient -notmatch 'SUPABASE_SERVICE_ROLE_KEY' -or
        $adminPage -match 'SUPABASE_SERVICE_ROLE_KEY|service_role' -or
        $adminPage -notmatch 'recoveryUserId|recoveryInvite' -or
        $adminMigration -notmatch 'CREATE TABLE phase2_private\.platform_admins' -or
        $adminMigration -notmatch 'platform_admin_audit_log' -or
        $adminMigration -notmatch 'profiles_business_status_check' -or
        $adminMigration -notmatch 'public_available_slots' -or
        $adminMigration -notmatch 'pg_advisory_xact_lock' -or
        $adminMigration -notmatch 'appointments_business_status_booking_guard' -or
        $adminTest -notmatch 'Identical business creation retry was not idempotent' -or
        -not (Test-Path -LiteralPath (Join-Path $repoRoot 'app/invite/page.tsx') -PathType Leaf)) {
      $errors.Add('Super Admin paths must verify a database admin grant, keep Auth Admin credentials server-only, and guard booking by activation status.')
    }
    $cleanup = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/phase2b/cleanup-inherited-service-role-grant.sql') -Raw
    if ($runner -notmatch "-d','phase2b_privilege_drift'.*cleanup-inherited-service-role-grant\.sql" -or
        $cleanup -notmatch 'REVOKE .* ON public\.appointments') {
      $errors.Add('Privilege-drift cleanup is not scoped to the disposable database containing the appointment table.')
    }
    Write-Output 'Phase 2B migration artifact present; static contract checks applied.'
  } else {
    Write-Output 'NOTE: Phase 2B migration artifact is not present; run-tests.ps1 will stop before Docker startup.'
  }

  if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Error $_ }
    exit 1
  }
  Write-Output 'PASS static-only checks: fixtures, actors, customer tenancy, ranking, phone vectors, concurrency design, local Docker safety, and untouched Phase 2A proposal.'
  exit 0
} finally {
  Pop-Location
}