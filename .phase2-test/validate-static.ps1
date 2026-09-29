$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Push-Location $repoRoot
try {
  $errors = [Collections.Generic.List[string]]::new()
  $fixtureRoot = Join-Path $repoRoot 'docs/phase-2b/fixtures'
  $required = @(
    '.phase2-test/docker-compose.yml',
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
    '.phase2-test/phase2b/concurrency.ps1',
    'app/api/bookings/route.js',
    'app/api/booking-management/route.js',
    'app/manage/page.js',
    'lib/bookingDatabase.js',
    '.phase2-test/phase2b/dst-assertions.sql',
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
      Where-Object { $_.FullName -notmatch '[\\/]\.work[\\/]' }
    Get-ChildItem -LiteralPath (Join-Path $repoRoot 'docs/phase-2b') -File -Recurse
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

  if ($combined -match 'https?://[a-z0-9-]+\.supabase\.co') { $errors.Add('Production-like Supabase URL found in test artifacts.') }
  if ($combined -match '(?i)(service[_-]?role|supabase[_-]?key|secret)\s*[:=]\s*["''][A-Za-z0-9._-]{24,}') { $errors.Add('Credential-like value found in test artifacts.') }
  if ($combined -match '(?i)(postgres|postgresql)://[^\s"'']+') { $errors.Add('Remote database URL found in test artifacts.') }
  if ($combined -match '-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----') { $errors.Add('Private key material found in test artifacts.') }
  if ($codeCombined -match '(?i)UTC\s*[+-]\s*[23]\b|[+-]0[23]:00\b') { $errors.Add('Hardcoded Jerusalem UTC offset found in test code/fixtures.') }

  $compose = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/docker-compose.yml') -Raw
  if ($compose -notmatch 'image:\s*postgres:17\.6-bookworm' -or
      $compose -notmatch 'network_mode:\s*none' -or
      $compose -match '(?m)^\s*ports\s*:') {
    $errors.Add('Docker configuration must use PostgreSQL 17.6, no network, and no published ports.')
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
    if ([regex]::Matches($concurrency, 'Start-Worker\s+''[AB]''').Count -ne 2 -or
      $concurrency -notmatch 'pg_stat_activity' -or
      $concurrency -notmatch '\$waiting\s+-eq\s+2' -or
      $concurrency -notmatch 'phase2_test\.wait_for_release' -or
      $concurrency -notmatch 'application_name IN') {
    $errors.Add('Concurrency test does not use two independent gated sessions.')
  }
  $runner = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/run-tests.ps1') -Raw
  if ($runner -notmatch 'phase2-local-\[a-f0-9\]\{12\}' -or
      $runner -notmatch 'docker context inspect' -or
      $runner -notmatch 'down.*--volumes.*--remove-orphans' -or
      $runner -notmatch 'phase2bMigration') {
    $errors.Add('One-command runner is missing local-target/destructive-action guards.')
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
        $serverContract -notmatch '(?i)rate limits/abuse protection' -or
        $serverContract -notmatch '(?i)identical public status') {
      $errors.Add('Phase 2B server contract does not document the phone-existence timing risk and route mitigation.')
    }

    $runner = Get-Content -LiteralPath (Join-Path $repoRoot '.phase2-test/run-tests.ps1') -Raw
    if ($runner -notmatch "-d','phase2b_privilege_drift'.*cleanup-inherited-service-role-grant\.sql" -or
        $runner -notmatch 'phase2b_custom_role_drift' -or
        $runner -notmatch 'phase2b_membership_drift') {
      $errors.Add('Phase 2B role-drift harness cleanup/database selection is incomplete.')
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
    $bookingRoute = Get-Content -LiteralPath (Join-Path $repoRoot 'app/api/bookings/route.js') -Raw
    $managementRoute = Get-Content -LiteralPath (Join-Path $repoRoot 'app/api/booking-management/route.js') -Raw
    $bookingDatabase = Get-Content -LiteralPath (Join-Path $repoRoot 'lib/bookingDatabase.js') -Raw
    $publicBookingPage = Get-Content -LiteralPath (Join-Path $repoRoot 'app/[slug]/page.js') -Raw
    if ($bookingDatabase -notmatch 'BOOKING_DATABASE_URL' -or
        $bookingRoute -notmatch 'booking_create' -or
        $bookingRoute -notmatch 'libphonenumber-js' -or
        $bookingRoute -notmatch 'randomBytes\(32\)' -or
        $managementRoute -notmatch 'customer_cancel_appointment' -or
      $managementRoute -notmatch 'createHash\(' -or
      $publicBookingPage -notmatch "fetch\('/api/bookings'" -or
      $publicBookingPage -notmatch "rpc\('public_available_slots'" -or
      $publicBookingPage -match "from\('appointments'\)") {
      $errors.Add('Customer booking/management routes must use the server database role and random token hashing.')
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