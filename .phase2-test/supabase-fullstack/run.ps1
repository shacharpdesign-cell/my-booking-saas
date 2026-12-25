param([switch]$SkipNotificationAutomation,[switch]$ProvisionOwnerOnly)
$script:keepStackRunning = $false

$ErrorActionPreference = 'Stop'
$projectId = 'booking-fullstack-isolated'
$networkName = 'booking-fullstack-isolated-net'
$scriptDir = $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $scriptDir '..\..')).Path
$configPath = Join-Path $scriptDir 'supabase\config.toml'
$phase2aSource = Join-Path $repoRoot 'docs\phase-2a\proposed-migration.sql'
$phase2aTransformer = Join-Path $repoRoot '.phase2-test\phase2a\transform-migration.ps1'
$phase2bMigration = Join-Path $repoRoot 'docs\phase-2b\proposed-migration.sql'
$phase2bFixtureSource = Join-Path $repoRoot '.phase2-test\phase2b\fixture-loader.sql'
$phase2bSeed = Join-Path $repoRoot 'docs\phase-2b\fixtures\synthetic-seed.sql'
$businessTypeCatalogSnapshot = Join-Path $repoRoot '.phase2-test\phase2b\business-type-catalog-before.sql'
$shimSourcePath = Join-Path $scriptDir 'docker-shim.cs'
$ports = @(55421, 55422, 55424)
$appPort = 3188
$fullStackEnvironmentNames = @(
  'PHASE2_LOCAL_SUPABASE_URL', 'PHASE2_LOCAL_SUPABASE_ANON_KEY',
  'PHASE2_LOCAL_SUPABASE_SERVICE_ROLE_KEY', 'PHASE2_LOCAL_ADMIN_EMAIL',
  'PHASE2_LOCAL_ADMIN_PASSWORD', 'PHASE2_LOCAL_CROSS_TENANT_USER_ID',
  'PHASE2_LOCAL_OWNER_EMAIL', 'PHASE2_LOCAL_OWNER_PASSWORD',
  'PHASE2_LOCAL_OWNER_NAME', 'PHASE2_LOCAL_OWNER_SLUG',
  'PHASE2_LOCAL_BOOKING_DATABASE_URL', 'PHASE2_LOCAL_BOOKING_DATABASE_CA',
  'PHASE2_LOCAL_RATE_LIMIT_SECRET', 'PHASE2_LOCAL_TRAINER_SESSION_ID',
  'PHASE2_LOCAL_TEST_OUTPUT_DIR', 'PHASE2_E2E_TRAINER_SESSION_ID',
  'NEXT_TELEMETRY_DISABLED'
)
$oldFullStackEnvironment = @{}
foreach ($name in $fullStackEnvironmentNames) {
  $oldFullStackEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
}
$expectedMappings = @{
  '55421' = '8000/tcp'
  '55422' = '5432/tcp'
  '55424' = '8025/tcp'
}
$oldPath = $env:PATH
$oldDocker = $env:PHASE2_REAL_DOCKER_EXE
$oldMarker = $env:PHASE2_DOCKER_SHIM_MARKER
$oldNode = $env:PHASE2_NODE_EXE
$oldShimScript = $env:PHASE2_DOCKER_SHIM_SCRIPT
$stackAttempted = $false
$script:runId = [guid]::NewGuid().ToString('N').Substring(0,12)
$runWorkRoot = Join-Path $repoRoot '.phase2-test\.work'
$runWorkDir = Join-Path $runWorkRoot "supabase-fullstack-$script:runId"
$script:dbContainerId = $null
$markerPath = Join-Path ([IO.Path]::GetTempPath()) "booking-supabase-shim-$([guid]::NewGuid().ToString('N')).txt"
$shimDir = Join-Path ([IO.Path]::GetTempPath()) "booking-supabase-docker-$([guid]::NewGuid().ToString('N'))"
$shimPath = Join-Path $shimDir 'docker.exe'
$ErrorActionPreference = 'Stop'

function Invoke-Docker([string[]]$Arguments) {
  $previousPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $result = & $script:realDocker --context $script:dockerContext @Arguments 2>&1
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousPreference
  }
  if ($exitCode -ne 0) {
    $operation = if ($Arguments.Count -gt 0) { [string]$Arguments[0] } else { 'unknown' }
    $failureLines = @($result | ForEach-Object { [string]$_ } | Select-Object -Last 8)
    $detail = ($failureLines -join ' | ') -replace 'eyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{10,}', '[jwt-redacted]'
    $detail = $detail -replace 'sb_(?:publishable|secret)_[A-Za-z0-9_-]+', '[supabase-key-redacted]'
    $detail = $detail -replace '(?i)(postgres(?:ql)?://)[^/@\s:]+(?::[^@/\s]*)?@', '$1[redacted]@'
    if ($detail.Length -gt 300) { $detail = $detail.Substring(0, 300) }
    $suffix = if ($detail) { ": $detail" } else { '' }
    throw "Local Docker operation '$operation' failed with exit code $exitCode$suffix"
  }
  return $result
}

function Invoke-LocalSqlFile([string]$RelativePath, [string]$Database = 'postgres') {
  if ($RelativePath -notmatch '^[A-Za-z0-9._/-]+$' -or
      $Database -notmatch '^[a-z][a-z0-9_]{0,62}$') {
    throw 'Refusing unexpected local SQL input.'
  }
  $sourcePath = [IO.Path]::GetFullPath((Join-Path $repoRoot ($RelativePath -replace '/', '\')))
  if (-not $sourcePath.StartsWith($repoRoot, [StringComparison]::OrdinalIgnoreCase) -or
      -not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
    throw 'Required synthetic SQL input is missing or outside the repository.'
  }
  $remotePath = "/tmp/booking-fullstack-$script:runId-$([IO.Path]::GetFileName($sourcePath))"
  $null = Invoke-Docker @('cp', $sourcePath, "${script:dbContainerId}:$remotePath")
  try {
    $null = Invoke-Docker @(
      'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', $Database,
      '-v', 'ON_ERROR_STOP=1', '-f', $remotePath
    )
  } catch {
    throw "Synthetic SQL file '$RelativePath' failed: $($_.Exception.Message)"
  }
}

function Invoke-LocalSql([string]$Sql, [string]$Database = 'postgres') {
  if ($Database -notmatch '^[a-z][a-z0-9_]{0,62}$' -or
      [string]::IsNullOrWhiteSpace($Sql)) {
    throw 'Refusing unexpected local SQL command.'
  }
  $null = Invoke-Docker @(
    'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', $Database,
    '-v', 'ON_ERROR_STOP=1', '-c', $Sql
  )
}

function Get-TestSecret {
  $bytes = New-Object byte[] 32
  $generator = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
  try {
    $generator.GetBytes($bytes)
  } finally {
    $generator.Dispose()
  }
  return ([BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant())
}

function Get-SupabaseStatusValue([string]$Name) {
  foreach ($lineObject in $script:supabaseOutput) {
    $line = [string]$lineObject
    if ($line.StartsWith("$Name=", [StringComparison]::Ordinal)) {
      $value = $line.Substring($Name.Length + 1).Trim()
      if (($value.StartsWith('"') -and $value.EndsWith('"')) -or
          ($value.StartsWith("'") -and $value.EndsWith("'"))) {
        $value = $value.Substring(1, $value.Length - 2)
      }
      if (-not [string]::IsNullOrWhiteSpace($value)) { return $value }
    }
  }
  throw "Supabase local status did not provide the required $Name value."
}

function New-LocalAuthUser([string]$Email, [string]$Password, [string]$ServiceRoleKey, [string]$Id = '') {
  $headers = @{
    apikey = $ServiceRoleKey
    Authorization = "Bearer $ServiceRoleKey"
  }
  $payloadObject = [ordered]@{
    email = $Email
    password = $Password
    email_confirm = $true
  }
  if ($Id) { $payloadObject.id = $Id }
  $payload = $payloadObject | ConvertTo-Json -Compress
  try {
    $user = Invoke-RestMethod -Method Post `
      -Uri 'http://127.0.0.1:55421/auth/v1/admin/users' `
      -Headers $headers -ContentType 'application/json' -Body $payload -TimeoutSec 20
  } catch {
    $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
    throw "Synthetic local Auth user creation failed (HTTP $status)."
  }
  if ([string]$user.id -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') {
    throw 'Synthetic local Auth did not return a valid user ID.'
  }
  return [string]$user.id
}

function Set-LocalBookingApiPassword([string]$Password) {
  $startInfo = New-Object System.Diagnostics.ProcessStartInfo
  $startInfo.FileName = $script:realDocker
  $startInfo.Arguments = "--context `"$script:dockerContext`" exec -i `"$script:dbContainerId`" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1"
  $startInfo.UseShellExecute = $false
  $startInfo.RedirectStandardInput = $true
  $startInfo.RedirectStandardOutput = $true
  $startInfo.RedirectStandardError = $true
  $startInfo.CreateNoWindow = $true
  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = $startInfo
  if (-not $process.Start()) { throw 'Could not start the local PostgreSQL password provisioning process.' }
  try {
    $process.StandardInput.WriteLine("\password booking_api")
    $process.StandardInput.WriteLine($Password)
    $process.StandardInput.WriteLine($Password)
    $process.StandardInput.Close()
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
      throw 'The local booking_api password was not provisioned.'
    }
  } finally {
    $process.Dispose()
  }
}

function Initialize-LocalDatabaseTls([string]$Password) {
  $dataDirectoryOutput = Invoke-Docker @(
    'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', 'postgres',
    '-At', '-v', 'ON_ERROR_STOP=1', '-c', 'SHOW data_directory'
  )
  $dataDirectory = ($dataDirectoryOutput | Out-String).Trim()
  if ($dataDirectory -cne '/var/lib/postgresql/data') {
    throw 'Unexpected Supabase PostgreSQL data directory; refusing local TLS setup.'
  }
  $opensslCandidates = @()
  $opensslCommand = Get-Command openssl.exe -ErrorAction SilentlyContinue
  if ($opensslCommand) { $opensslCandidates += $opensslCommand.Source }
  $opensslCandidates += Join-Path $env:ProgramFiles 'Git\usr\bin\openssl.exe'
  if (${env:ProgramFiles(x86)}) {
    $opensslCandidates += Join-Path ${env:ProgramFiles(x86)} 'Git\usr\bin\openssl.exe'
  }
  $opensslPath = $opensslCandidates |
    Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } |
    Select-Object -First 1
  if (-not $opensslPath) {
    throw 'A local OpenSSL executable is required to configure verified TLS for the isolated database.'
  }

  $caKeyPath = Join-Path $runWorkDir 'booking-fullstack-ca.key'
  $caPath = Join-Path $runWorkDir 'booking-fullstack-ca.crt'
  $serverKeyPath = Join-Path $runWorkDir 'booking-fullstack-server.key'
  $serverCsrPath = Join-Path $runWorkDir 'booking-fullstack-server.csr'
  $serverCertPath = Join-Path $runWorkDir 'booking-fullstack-server.crt'
  $serverExtensionsPath = Join-Path $runWorkDir 'booking-fullstack-server.ext'
  $previousPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $null = & $opensslPath req -x509 -newkey rsa:2048 -nodes -days 1 `
      -keyout $caKeyPath -out $caPath -subj '/CN=booking-fullstack-local-ca' `
      -addext 'basicConstraints=critical,CA:TRUE' 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the disposable local TLS CA.' }
    $null = & $opensslPath req -newkey rsa:2048 -nodes `
      -keyout $serverKeyPath -out $serverCsrPath -subj '/CN=127.0.0.1' 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the disposable local PostgreSQL TLS key.' }
    [IO.File]::WriteAllText(
      $serverExtensionsPath,
      "subjectAltName=IP:127.0.0.1,DNS:localhost`nextendedKeyUsage=serverAuth`n",
      (New-Object System.Text.UTF8Encoding($false))
    )
    $null = & $opensslPath x509 -req -in $serverCsrPath -CA $caPath -CAkey $caKeyPath `
      -CAcreateserial -out $serverCertPath -days 1 -extfile $serverExtensionsPath 2>&1
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the disposable local PostgreSQL TLS certificate.' }
  } finally {
    $ErrorActionPreference = $previousPreference
  }
  Remove-Item -LiteralPath $caKeyPath, $serverCsrPath, $serverExtensionsPath -Force

  $null = Invoke-Docker @(
    'cp', $caPath, "${script:dbContainerId}:$dataDirectory/booking-fullstack-ca.crt"
  )
  $null = Invoke-Docker @(
    'cp', $serverKeyPath, "${script:dbContainerId}:$dataDirectory/booking-fullstack-server.key"
  )
  $null = Invoke-Docker @(
    'cp', $serverCertPath, "${script:dbContainerId}:$dataDirectory/booking-fullstack-server.crt"
  )
  $null = Invoke-Docker @(
    'exec', '--user', '0:0', $script:dbContainerId, 'chown', 'postgres:postgres',
    "$dataDirectory/booking-fullstack-server.key", "$dataDirectory/booking-fullstack-server.crt"
  )
  $null = Invoke-Docker @(
    'exec', '--user', '0:0', $script:dbContainerId, 'chmod', '600',
    "$dataDirectory/booking-fullstack-server.key"
  )
  $null = Invoke-Docker @(
    'exec', '--user', '0:0', $script:dbContainerId, 'chmod', '644',
    "$dataDirectory/booking-fullstack-server.crt", "$dataDirectory/booking-fullstack-ca.crt"
  )
  $tlsConfigPath = Join-Path $runWorkDir 'booking-fullstack-postgresql.conf'
  [IO.File]::WriteAllText(
    $tlsConfigPath,
    "ssl = 'on'`nssl_cert_file = '$dataDirectory/booking-fullstack-server.crt'`nssl_key_file = '$dataDirectory/booking-fullstack-server.key'`n",
    (New-Object System.Text.UTF8Encoding($false))
  )
  $remoteTlsConfigPath = "/tmp/booking-fullstack-$script:runId-postgresql.conf"
  $null = Invoke-Docker @(
    'cp', $tlsConfigPath, "${script:dbContainerId}:$remoteTlsConfigPath"
  )
  $null = Invoke-Docker @(
    'exec', '--user', '0:0', $script:dbContainerId, 'sh', '-c',
    "set -e; cat $remoteTlsConfigPath >> $dataDirectory/postgresql.auto.conf; rm -f $remoteTlsConfigPath"
  )
  $null = Invoke-Docker @('restart', $script:dbContainerId)
  $databaseReady = $false
  $deadline = [DateTime]::UtcNow.AddSeconds(60)
  do {
    try {
      $null = Invoke-Docker @(
        'exec', $script:dbContainerId, 'pg_isready', '-U', 'postgres', '-d', 'postgres'
      )
      $databaseReady = $true
    } catch {
      Start-Sleep -Seconds 1
    }
  } while (-not $databaseReady -and [DateTime]::UtcNow -lt $deadline)
  if (-not $databaseReady) {
    throw 'The isolated PostgreSQL container did not become ready after enabling TLS.'
  }
  foreach ($serviceName in @(
    "supabase_auth_$projectId",
    "supabase_rest_$projectId"
  )) {
    $serviceIds = @(Invoke-Docker @('ps', '-q', '--filter', "name=^/$serviceName$"))
    if ($serviceIds.Count -ne 1) {
      throw "Expected one local $serviceName container after the database restart."
    }
    $null = Invoke-Docker @('restart', [string]$serviceIds[0])
  }
  foreach ($healthUrl in @(
    'http://127.0.0.1:55421/auth/v1/health',
    'http://127.0.0.1:55421/rest/v1/'
  )) {
    $serviceHealthy = $false
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
      try {
        $healthResponse = Invoke-WebRequest -Uri $healthUrl -TimeoutSec 3 -UseBasicParsing
        $serviceHealthy = $healthResponse.StatusCode -eq 200
      } catch {
        Start-Sleep -Seconds 1
      }
    } while (-not $serviceHealthy -and [DateTime]::UtcNow -lt $deadline)
    if (-not $serviceHealthy) {
      throw 'A local Supabase service did not recover after the isolated database TLS restart.'
    }
  }
  Assert-LoopbackBindings

  $sslEnabled = ''
  $deadline = [DateTime]::UtcNow.AddSeconds(30)
  do {
    $sslEnabled = (Invoke-Docker @(
      'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', 'postgres',
      '-At', '-v', 'ON_ERROR_STOP=1', '-c', "SELECT current_setting('ssl')"
    ) | Out-String).Trim()
    if ($sslEnabled -ceq 'on') { break }
    Start-Sleep -Seconds 1
  } while ([DateTime]::UtcNow -lt $deadline)
  if ($sslEnabled -cne 'on') { throw 'Local Supabase PostgreSQL did not enable TLS.' }

  if (-not (Test-Path -LiteralPath $caPath -PathType Leaf)) {
    throw 'Local PostgreSQL TLS CA could not be collected for the test process.'
  }
  Set-LocalBookingApiPassword $Password
  return [Convert]::ToBase64String([IO.File]::ReadAllBytes($caPath))
}

function Invoke-LocalSupabaseFullStackE2E {
  $appListeners = @(Get-NetTCPConnection -State Listen -LocalPort $appPort -ErrorAction SilentlyContinue)
  if ($appListeners.Count -gt 0) {
    throw "Refusing full-stack E2E because TCP port $appPort already has a listener."
  }

  Invoke-SupabaseCli @('status', '--workdir', $scriptDir, '--output', 'env')
  if ($script:supabaseExitCode -ne 0) {
    throw 'Supabase local status could not provide local Auth/PostgREST credentials.'
  }
  $anonKey = Get-SupabaseStatusValue 'ANON_KEY'
  $serviceRoleKey = Get-SupabaseStatusValue 'SERVICE_ROLE_KEY'
  $apiUrl = Get-SupabaseStatusValue 'API_URL'
  if ($apiUrl -cne 'http://127.0.0.1:55421') {
    throw 'Supabase status reported an unexpected API URL; refusing full-stack E2E.'
  }

  $runTag = $script:runId
  $adminEmail = "admin-$runTag@example.test"
  $adminPassword = Get-TestSecret
  $crossTenantEmail = "cross-tenant-$runTag@example.test"
  $crossTenantPassword = Get-TestSecret
  $ownerEmail = "owner-$runTag@example.test"
  $ownerPassword = Get-TestSecret
  $ownerName = "Local E2E owner $runTag"
  $ownerSlug = "local-e2e-$runTag"
  $adminId = New-LocalAuthUser $adminEmail $adminPassword $serviceRoleKey
  $crossTenantId = New-LocalAuthUser $crossTenantEmail $crossTenantPassword $serviceRoleKey
  $script:ownerId = if ($SkipNotificationAutomation -or $ProvisionOwnerOnly) {
    New-LocalAuthUser $ownerEmail $ownerPassword $serviceRoleKey
  } else {
    'a0000000-0000-4000-8000-000000000001'
  }

  $seedSql = @"
INSERT INTO public.profiles
  (id, business_name, slug, business_type, business_status, weekly_hours)
VALUES
  ('$crossTenantId', 'SYNTHETIC CROSS TENANT', 'cross-tenant-$runTag',
   'barber', 'active', '{}'::jsonb);
INSERT INTO public.booking_policies(profile_id,lead_time_minutes,advance_booking_days,buffer_minutes,reschedule_notice_hours)
SELECT id,0,365,0,24 FROM public.profiles WHERE id='$crossTenantId'
ON CONFLICT(profile_id) DO UPDATE SET lead_time_minutes=0,advance_booking_days=365,buffer_minutes=0,reschedule_notice_hours=24;
INSERT INTO phase2_private.platform_admins (user_id) VALUES ('$adminId');
UPDATE public.profiles
SET business_type = 'trainer',
    business_status = 'active',
    weekly_hours = jsonb_build_object(
      '0', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00'),
      '1', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00'),
      '2', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00'),
      '3', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00'),
      '4', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00'),
      '5', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00'),
      '6', jsonb_build_object('is_open', true, 'start', '08:00', 'end', '18:00')
    )
WHERE id = 'a0000000-0000-4000-8000-000000000002';
"@
  Invoke-LocalSql $seedSql
  Invoke-LocalSqlFile '.phase2-test/phase2b/trainer-api-integration-setup.sql'
  $trainerSessionOutput = Invoke-Docker @(
    'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', 'postgres',
    '-At', '-v', 'ON_ERROR_STOP=1', '-c',
    "SELECT session_id::text FROM phase2_test.trainer_api_target WHERE profile_id='a0000000-0000-4000-8000-000000000002'"
  )
  $trainerSessionId = ($trainerSessionOutput | Out-String).Trim()
  if ($trainerSessionId -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') {
    throw 'Synthetic trainer API session provisioning returned an invalid session ID.'
  }

  $databasePassword = Get-TestSecret
  $databaseCa = Initialize-LocalDatabaseTls $databasePassword
  $databaseUrl = "postgresql://booking_api:${databasePassword}@127.0.0.1:55422/postgres?sslmode=verify-full"
  $rateLimitSecret = Get-TestSecret
  $testOutputDir = Join-Path $runWorkDir 'test-results'
  $env:PHASE2_LOCAL_SUPABASE_URL = 'http://127.0.0.1:55421'
  $env:PHASE2_LOCAL_SUPABASE_ANON_KEY = $anonKey
  $env:PHASE2_LOCAL_SUPABASE_SERVICE_ROLE_KEY = $serviceRoleKey
  $env:PHASE2_LOCAL_ADMIN_EMAIL = $adminEmail
  $env:PHASE2_LOCAL_ADMIN_PASSWORD = $adminPassword
  $env:PHASE2_LOCAL_CROSS_TENANT_USER_ID = $crossTenantId
  $env:PHASE2_LOCAL_OWNER_EMAIL = $ownerEmail
  $env:PHASE2_LOCAL_OWNER_PASSWORD = $ownerPassword
  $env:PHASE2_LOCAL_OWNER_NAME = $ownerName
  $env:PHASE2_LOCAL_OWNER_SLUG = $ownerSlug
  if ($ProvisionOwnerOnly) {
    $loginBody = @{email=$ownerEmail;password=$ownerPassword}|ConvertTo-Json -Compress
    $login = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:55421/auth/v1/token?grant_type=password' -Headers @{apikey=$anonKey} -ContentType 'application/json' -Body $loginBody
    $rpcBody = @{p_business_name=$ownerName;p_slug=$ownerSlug;p_business_type='barber'}|ConvertTo-Json -Compress
    $rpcHeaders = @{apikey=$anonKey;Authorization="Bearer $($login.access_token)"}
    $rpc = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:55421/rest/v1/rpc/complete_owner_onboarding' -Headers $rpcHeaders -ContentType 'application/json' -Body $rpcBody
    if ($rpc -ne $true) { throw 'Synthetic owner onboarding RPC did not create the profile' }

    $profile = Invoke-RestMethod -Method Get -Uri "http://127.0.0.1:55421/rest/v1/profiles?select=id,business_name,slug,business_type&slug=eq.$ownerSlug" -Headers $rpcHeaders
    if ($profile.Count -ne 1 -or $profile[0].id -ne $script:ownerId) { throw 'Synthetic owner profile UUID does not match the Auth owner UUID' }

    $credentialDir = 'C:\secure-release'
    $credentialFile = Join-Path $credentialDir 'isolated-smart-fill-owner.txt'
    New-Item -ItemType Directory -Path $credentialDir -Force | Out-Null
    Set-Content -LiteralPath $credentialFile -Encoding UTF8 -NoNewline -Value "Email=$ownerEmail`r`nPassword=$ownerPassword`r`nURL=http://127.0.0.1:3188/panel`r`nAuth UUID=$script:ownerId`r`nProfile UUID=$($profile[0].id)`r`n"

    $script:keepStackRunning = $true
    $env:NEXT_PUBLIC_SUPABASE_URL = 'http://127.0.0.1:55421'
    $env:NEXT_PUBLIC_SUPABASE_ANON_KEY = $anonKey
    $env:PILOT_MAINTENANCE_MODE = 'false'
    $app = Start-Process -FilePath 'cmd.exe' -ArgumentList '/d','/c','npm.cmd','run','dev','--','--hostname','127.0.0.1','--port','3188' -WorkingDirectory $repoRoot -PassThru -WindowStyle Hidden
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
      try { $healthy = (Invoke-WebRequest -Uri 'http://127.0.0.1:3188/' -TimeoutSec 3 -UseBasicParsing).StatusCode -eq 200 } catch { $healthy = $false }
      if (-not $healthy) { Start-Sleep -Seconds 1 }
    } while (-not $healthy -and [DateTime]::UtcNow -lt $deadline)
    if (-not $healthy) { throw 'Persistent local app did not become ready' }
    Write-Output "OWNER_PROVISIONED=$script:ownerId"
    Write-Output "OWNER_PROFILE=$($profile[0].id)"
    Write-Output "OWNER_CREDENTIAL_FILE=$credentialFile"
    Write-Output 'APP_URL=http://127.0.0.1:3188'
    return
  }
  $env:PHASE2_LOCAL_OWNER_ID = $script:ownerId
  $env:PHASE2_LOCAL_BOOKING_DATABASE_URL = $databaseUrl
  $env:PHASE2_LOCAL_BOOKING_DATABASE_CA = $databaseCa
  $env:PHASE2_LOCAL_RATE_LIMIT_SECRET = $rateLimitSecret
  $env:PHASE2_LOCAL_TRAINER_SESSION_ID = $trainerSessionId
  $env:PHASE2_LOCAL_TEST_OUTPUT_DIR = $testOutputDir
  $env:PHASE2_E2E_TRAINER_SESSION_ID = $trainerSessionId

  if ($SkipNotificationAutomation) {
    $ownerLoginBody = @{ email=$ownerEmail; password=$ownerPassword } | ConvertTo-Json -Compress
    $ownerLogin = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:55421/auth/v1/token?grant_type=password' -Headers @{apikey=$anonKey} -ContentType 'application/json' -Body $ownerLoginBody
    $ownerToken = [string]$ownerLogin.access_token
    if ($ownerToken.Length -lt 20) { throw 'Synthetic owner login did not return a valid access token' }
    $ownerRpcBody = @{ p_business_name=$ownerName; p_slug=$ownerSlug; p_business_type='barber' } | ConvertTo-Json -Compress
    $ownerRpcHeaders = @{ apikey=$anonKey; Authorization="Bearer $ownerToken" }
    $ownerRpc = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:55421/rest/v1/rpc/complete_owner_onboarding' -Headers $ownerRpcHeaders -ContentType 'application/json' -Body $ownerRpcBody
    if ($ownerRpc -ne $true) { throw 'Synthetic owner onboarding RPC did not create the profile' }

    $ownerVerifySql = "SELECT id::text FROM public.profiles WHERE slug='$ownerSlug' AND id='$script:ownerId'::uuid"
    $ownerVerify = Invoke-Docker @('exec',$script:dbContainerId,'psql','-X','-U','postgres','-d','postgres','-At','-v','ON_ERROR_STOP=1','-c',$ownerVerifySql)
    if (($ownerVerify | Out-String).Trim() -ne $script:ownerId) { throw 'Synthetic owner profile UUID does not match the Auth owner UUID' }
  }

  $playwright = Join-Path $repoRoot 'node_modules\.bin\playwright.cmd'
  if (-not (Test-Path -LiteralPath $playwright -PathType Leaf)) {
    throw 'Local Playwright executable is unavailable; refusing to run synthetic E2E.'
  }
  $env:NEXT_TELEMETRY_DISABLED = '1'
  Invoke-LocalSql "UPDATE phase2_private.pilot_control SET writes_enabled=true, updated_at=clock_timestamp() WHERE singleton=true"
  if ($SkipNotificationAutomation) {
    & $playwright test --config=.phase2-test/supabase-fullstack/playwright-smart-fill.config.js
  } else {
    & $playwright test --config=playwright.supabase-fullstack.config.js
  }
  $playwrightExitCode = $LASTEXITCODE
  Invoke-LocalSql "UPDATE phase2_private.pilot_control SET writes_enabled=false, updated_at=clock_timestamp() WHERE singleton=true"
  if ($playwrightExitCode -ne 0) {
    $authContainerIds = @(Invoke-Docker @('ps', '-q', '--filter', "name=supabase_auth_$projectId"))
    if ($authContainerIds.Count -eq 1) {
      try {
        $authLogs = Invoke-Docker @('logs', '--tail', '80', $authContainerIds[0])
        $safeAuthLines = @(
          foreach ($lineObject in $authLogs) {
            $line = [string]$lineObject
            if ($line -match '(?i)error|failed|fatal|panic|invalid') {
              $line = $line -replace '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[email-redacted]'
              $line = $line -replace 'eyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{10,}', '[jwt-redacted]'
              $line = $line -replace 'sb_(?:publishable|secret)_[A-Za-z0-9_-]+', '[supabase-key-redacted]'
              $line = $line -replace '(?i)(postgres(?:ql)?://)[^/@\s:]+(?::[^@/\s]*)?@', '$1[redacted]@'
              if ($line.Length -gt 300) { $line = $line.Substring(0, 300) }
              $line
            }
          }
        )
        if ($safeAuthLines.Count -gt 0) {
          Write-Output "Sanitized local Auth diagnostics: $(($safeAuthLines | Select-Object -Last 6) -join ' | ')"
        }
      } catch {
        Write-Output 'Sanitized local Auth diagnostics were unavailable.'
      }
    }
    if ($runWorkDir -and (Test-Path -LiteralPath $runWorkDir -PathType Container)) {
      $diagnosticDir = 'C:\secure-release\supabase-fullstack-failure'
      Remove-Item -LiteralPath $diagnosticDir -Recurse -Force -ErrorAction SilentlyContinue
      Copy-Item -LiteralPath $runWorkDir -Destination $diagnosticDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    throw "Full-stack Playwright E2E failed with exit code $playwrightExitCode."
  }
  $remainingAppListeners = @(Get-NetTCPConnection -State Listen -LocalPort $appPort -ErrorAction SilentlyContinue)
  if ($remainingAppListeners.Count -gt 0) {
    throw 'The local Next.js E2E server remained listening after Playwright completed.'
  }
  Assert-LoopbackBindings
  Write-Output 'PASS: Real local Auth confirmation, PostgREST/RLS, owner settings, admin authorization, barber booking/cancellation, trainer capacity/cancellation, and TLS-verified booking API E2E.'
}

function Initialize-SyntheticDatabase {
  if (-not (Test-Path -LiteralPath $phase2aSource -PathType Leaf) -or
      -not (Test-Path -LiteralPath $phase2aTransformer -PathType Leaf) -or
      -not (Test-Path -LiteralPath $phase2bMigration -PathType Leaf) -or
      -not (Test-Path -LiteralPath $phase2bFixtureSource -PathType Leaf) -or
      -not (Test-Path -LiteralPath $phase2bSeed -PathType Leaf) -or
      -not (Test-Path -LiteralPath $businessTypeCatalogSnapshot -PathType Leaf)) {
    throw 'A required reviewed synthetic migration input is missing.'
  }
  $null = New-Item -ItemType Directory -Path $runWorkDir -Force
  $phase2aCopy = Join-Path $runWorkDir 'phase2a-synthetic.sql'
  & powershell.exe -NoProfile -File $phase2aTransformer `
    -SourcePath $phase2aSource -OutputPath $phase2aCopy
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $phase2aCopy -PathType Leaf)) {
    throw 'Could not produce the guarded synthetic Phase 2A migration copy.'
  }

  Invoke-LocalSqlFile '.phase2-test/supabase-fullstack/bootstrap.sql'
  Invoke-LocalSql 'GRANT anon, authenticated TO postgres'
  Invoke-LocalSqlFile '.phase2-test/phase2a/synthetic-baseline-data.sql'
  Invoke-LocalSqlFile ".phase2-test/.work/supabase-fullstack-$script:runId/phase2a-synthetic.sql"
  Invoke-LocalSqlFile '.phase2-test/phase2a/assertions.sql'
  Invoke-LocalSqlFile '.phase2-test/phase2b/actors.sql'
  Invoke-LocalSqlFile '.phase2-test/supabase-fullstack/phase2b-service-role-fixture.sql'
  Invoke-LocalSqlFile 'docs/phase-2b/proposed-migration.sql'
  Invoke-LocalSql 'GRANT booking_api TO postgres'
  $authAccess = Invoke-Docker @(
    'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', 'postgres',
    '-At', '-v', 'ON_ERROR_STOP=1', '-c',
    "SELECT pg_catalog.pg_get_userbyid(proowner) || '|' || has_schema_privilege('booking_executor','auth','USAGE') || '|' || has_function_privilege('booking_executor','phase2_private.current_auth_uid()','EXECUTE') FROM pg_catalog.pg_proc WHERE oid='phase2_private.current_auth_uid()'::regprocedure"
  )
  if (($authAccess | Out-String).Trim() -cne 'postgres|false|true') {
    throw "Auth subject helper privilege audit failed: $(($authAccess | Out-String).Trim())"
  }

  $loader = [IO.File]::ReadAllText($phase2bFixtureSource)
  $seed = [IO.File]::ReadAllText($phase2bSeed)
  $includeDirective = '\i /workspace/docs/phase-2b/fixtures/synthetic-seed.sql'
  if ([regex]::Matches($loader, [regex]::Escape($includeDirective)).Count -ne 1) {
    throw 'The Phase 2B fixture loader no longer has the expected single synthetic seed include.'
  }
  $loader = $loader.Replace($includeDirective, $seed)
  $generatedLoader = Join-Path $runWorkDir 'phase2b-fixture-loader.sql'
  [IO.File]::WriteAllText($generatedLoader, $loader, (New-Object System.Text.UTF8Encoding($false)))
  Invoke-LocalSqlFile ".phase2-test/.work/supabase-fullstack-$script:runId/phase2b-fixture-loader.sql"
  Invoke-LocalSqlFile '.phase2-test/phase2b/assertions.sql'
  Invoke-LocalSqlFile '.phase2-test/phase2b/business-type-catalog-before.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261029120000_business_type.sql'
  Invoke-LocalSqlFile 'supabase/tests/business_type_modules.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261029160000_platform_admin_mvp.sql'
  Invoke-LocalSqlFile 'supabase/tests/platform_admin_mvp.sql'
  Invoke-LocalSqlFile 'supabase/tests/weekly_hours_owner.sql'
  Invoke-LocalSqlFile 'supabase/tests/weekly_hours_availability.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261030110000_trainer_sessions_mvp.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261030140000_trainer_series_listing.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261215000000_full_product_foundations.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261215000001_multi_working_intervals.sql'
  Invoke-LocalSql 'DO $role$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname=''booking_executor'') THEN CREATE ROLE booking_executor NOLOGIN NOINHERIT; END IF; END $role$; GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres'
  Invoke-LocalSqlFile 'supabase/migrations/20261216000000_beauty_group_fitness_types.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261218000000_professional_group_fitness.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261218000000_professional_group_fitness.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261219000000_booking_growth_engine.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261221000000_smart_growth_actions.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261222000000_notifications_automation.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261226010000_notification_operational_status.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261223000000_wellness_business_type.sql'
  Invoke-LocalSqlFile 'supabase/tests/wellness_business_type.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261225000000_whatsapp_cloud_infrastructure.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261226000000_waitlist_offers_readiness.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261226020000_waitlist_booking_api_grant.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261226030000_owner_waitlist_offer_consent.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261226040000_owner_onboarding_starter_services.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261229000000_barber_behavioral_smart_fill.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261234000000_branding_social_storage.sql'
  Invoke-LocalSqlFile 'supabase/migrations/20261234100000_transactional_wizard_onboarding.sql'
  Invoke-LocalSqlFile 'docs/phase-2b/fixtures/barber-smart-fill-180x1000.sql'
  if ($SkipNotificationAutomation) {
    $null = $ownerSlug
  }
  Invoke-LocalSqlFile 'supabase/tests/barber_smart_fill.sql'
  Invoke-LocalSqlFile 'supabase/tests/waitlist_offers_readiness.sql'
  Invoke-LocalSqlFile 'supabase/tests/whatsapp_cloud_infrastructure.sql'
  if (-not $SkipNotificationAutomation -and -not $ProvisionOwnerOnly) {
    Invoke-LocalSqlFile 'supabase/tests/notifications_automation.sql'
    Invoke-LocalSqlFile 'supabase/tests/notification_operational_status.sql'
  }
  Invoke-LocalSqlFile 'supabase/tests/trainer_sessions_mvp.sql'

  $roleAudit = Invoke-Docker @(
    'exec', $script:dbContainerId, 'psql', '-X', '-U', 'postgres', '-d', 'postgres',
    '-At', '-v', 'ON_ERROR_STOP=1', '-c',
    "SELECT bool_and(NOT rolsuper AND NOT rolbypassrls) FROM pg_catalog.pg_roles WHERE rolname IN ('booking_api','booking_executor')"
  )
  if (($roleAudit | Out-String).Trim() -cne 't') {
    throw 'Synthetic Supabase booking-role privilege audit failed.'
  }
  Write-Output 'PASS: Phase 2A/2B synthetic setup, business/admin/trainer migrations, RLS assertions, weekly-hours persistence, and booking-role audit.'
}

function Invoke-SupabaseCli([string[]]$Arguments) {
  $previousPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $script:supabaseOutput = @(& npx --yes supabase@3.4.0 @Arguments 2>&1)
    $script:supabaseExitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousPreference
  }
}

function Get-SafeStartupDiagnostics {
  $safeLines = @(
    foreach ($rawLine in $script:supabaseOutput) {
      $line = [string]$rawLine
      $line = $line -replace '(?i)("(?:ANON_KEY|SERVICE_ROLE_KEY|SECRET_KEY|JWT_SECRET|DB_URL)"\s*:\s*")[^"]*(")', '$1[redacted]$2'
      $line = $line -replace '(?i)((?:ANON_KEY|SERVICE_ROLE_KEY|SECRET_KEY|JWT_SECRET|DB_URL)\s*=\s*)[^\s,]+', '$1[redacted]'
      $line = $line -replace 'sb_(?:publishable|secret)_[A-Za-z0-9_-]+', '[supabase-key-redacted]'
      $line = $line -replace 'eyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{10,}', '[jwt-redacted]'
      $line = $line -replace '(?i)(postgres(?:ql)?://)[^/@\s:]+(?::[^@/\s]*)?@', '$1[redacted]@'
      if ($line -match '(?i)error|failed|could not|unable|invalid|exception|not found|refus') {
        $line
      }
    }
  )
  return ($safeLines | Select-Object -First 5) -join ' | '
}

function Assert-NoUnsafeOverrides {
  $names = @(
    'DOCKER_HOST', 'DOCKER_CONTEXT', 'DOCKER_TLS', 'DOCKER_TLS_VERIFY',
    'DOCKER_CERT_PATH', 'DATABASE_URL', 'SUPABASE_DB_URL', 'POSTGRES_URL',
    'SUPABASE_ACCESS_TOKEN', 'SUPABASE_PROJECT_ID', 'SUPABASE_URL',
    'SUPABASE_SERVICE_ROLE_KEY', 'BOOKING_DATABASE_URL',
    'NEXT_PUBLIC_SUPABASE_URL', 'NEXT_PUBLIC_SUPABASE_ANON_KEY',
    'BOOKING_DATABASE_CA', 'BOOKING_RATE_LIMIT_SECRET',
    'PGHOST', 'PGHOSTADDR', 'PGPORT', 'PGDATABASE', 'PGUSER', 'PGPASSWORD',
    'PGSSLMODE', 'PGSSLROOTCERT', 'PGSERVICE', 'PGSERVICEFILE', 'PGOPTIONS'
  )
  $names += $fullStackEnvironmentNames
  $set = @($names | Where-Object {
    -not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($_))
  })
  if ($set.Count -gt 0) {
    throw "Refusing startup with pre-set endpoint/credential overrides: $($set -join ', ')."
  }
}

function Assert-LocalDocker {
  $context = (& $script:realDocker context show 2>$null | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $context -cne 'desktop-linux') {
    throw 'Only the verified Docker Desktop Linux context is allowed.'
  }
  $endpoint = (& $script:realDocker --context $context context inspect $context --format '{{json .Endpoints.docker.Host}}' 2>$null | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $endpoint -cne '"npipe:////./pipe/dockerDesktopLinuxEngine"') {
    throw 'Docker endpoint is not the local Docker Desktop Linux engine.'
  }
  $platform = (& $script:realDocker --context $context info --format '{{.OSType}}' 2>$null | Out-String).Trim()
  if ($LASTEXITCODE -ne 0 -or $platform -cne 'linux') {
    throw 'The selected Docker engine is not a local Linux engine.'
  }
  $script:dockerContext = $context
}

function Assert-NoProjectArtifacts {
  $containers = @(Invoke-Docker @('ps', '-aq', '--filter', "name=$projectId"))
  $volumes = @(Invoke-Docker @('volume', 'ls', '-q', '--filter', "name=$projectId"))
  $networks = @(Invoke-Docker @('network', 'ls', '-q', '--filter', "name=^$networkName$"))
  if ($containers.Count -gt 0 -or $volumes.Count -gt 0 -or $networks.Count -gt 0) {
    throw 'The isolated project already has Docker artifacts; inspect them before reusing this test runner.'
  }
  foreach ($port in $ports) {
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    if ($listeners.Count -gt 0) {
      throw "Refusing to start because TCP port $port already has a listener."
    }
  }
}

function Assert-LoopbackBindings {
  $containerIds = @(Invoke-Docker @('ps', '-q', '--filter', "name=$projectId"))
  if ($containerIds.Count -lt 5) {
    throw 'Expected local Supabase containers are not all running.'
  }

  $seen = @{}
  foreach ($id in $containerIds) {
    $name = (Invoke-Docker @('inspect', '--format', '{{.Name}}', $id) | Out-String).Trim()
    if ($name -notmatch "^/supabase_[a-z0-9_-]+_$([regex]::Escape($projectId))$") {
      throw 'An unexpected container matched the isolated Supabase project filter.'
    }
    $raw = Invoke-Docker @('inspect', '--format', '{{json .HostConfig.PortBindings}}', $id)
    $bindings = $raw | ConvertFrom-Json
    if ($null -eq $bindings) { continue }
    foreach ($property in $bindings.PSObject.Properties) {
      foreach ($binding in @($property.Value)) {
        if ($binding.HostIp -cne '127.0.0.1') {
          throw "Unsafe Docker port binding detected; refusing test execution."
        }
        $hostPort = [string]$binding.HostPort
        $expectedContainerPort = $expectedMappings[$hostPort]
        if ($null -eq $expectedContainerPort -or $expectedContainerPort -cne $property.Name) {
          throw 'Unexpected Docker-published port detected; refusing test execution.'
        }
        $seen[$hostPort] = $true
      }
    }
  }
  foreach ($port in $ports) {
    $portKey = [string]$port
    if (-not $seen.ContainsKey($portKey)) {
      throw "Expected loopback-only port $port was not published."
    }
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    $unsafeListeners = @($listeners | Where-Object { $_.LocalAddress -cne '127.0.0.1' })
    if ($listeners.Count -eq 0 -or $unsafeListeners.Count -gt 0) {
      throw "TCP port $port is not confirmed as IPv4-loopback-only on Windows."
    }
  }
  $ipv6Listeners = @(
    Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
      Where-Object { $_.LocalPort -in $ports -and $_.LocalAddress -match ':' }
  )
  if ($ipv6Listeners.Count -gt 0) {
    throw 'An IPv6 listener exists for a local Supabase test port.'
  }
}

function Stop-IsolatedStack {
  Invoke-SupabaseCli @('stop', '--project-id', $projectId, '--no-backup', '--workdir', $scriptDir)
  if ($script:supabaseExitCode -ne 0) {
    throw 'The isolated Supabase stack could not be stopped safely.'
  }
  foreach ($port in $ports) {
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    if ($listeners.Count -gt 0) {
      throw "Local Supabase port $port remains exposed after cleanup."
    }
  }
  $remainingContainers = @(Invoke-Docker @('ps', '-aq', '--filter', "name=$projectId"))
  $remainingVolumes = @(Invoke-Docker @('volume', 'ls', '-q', '--filter', "name=$projectId"))
  if ($remainingContainers.Count -gt 0 -or $remainingVolumes.Count -gt 0) {
    throw 'Isolated Supabase containers or volumes remain after cleanup.'
  }
  $networks = @(Invoke-Docker @('network', 'ls', '-q', '--filter', "name=^$networkName$"))
  if ($networks.Count -gt 0) {
    $labelsJson = Invoke-Docker @('network', 'inspect', '--format', '{{json .Labels}}', $networkName)
    $labels = $labelsJson | ConvertFrom-Json
    $attachedContainers = (Invoke-Docker @('network', 'inspect', '--format', '{{len .Containers}}', $networkName) | Out-String).Trim()
    if ($labels.'com.supabase.cli.project' -cne $projectId -or $attachedContainers -cne '0') {
      throw 'Refusing to remove a network that is not empty and owned by this isolated test project.'
    }
    $null = Invoke-Docker @('network', 'rm', $networkName)
    if (@(Invoke-Docker @('network', 'ls', '-q', '--filter', "name=^$networkName$")).Count -gt 0) {
      throw 'The isolated local Docker network remains after cleanup.'
    }
  }
}

function Assert-CliUsesDockerShim {
  $probeId = "shim-probe-$([guid]::NewGuid().ToString('N'))"
  $probeName = "booking-supabase-$probeId"
  $image = 'public.ecr.aws/supabase/postgres:17.12.0.002'
  $null = Invoke-Docker @(
    'create', '--name', $probeName,
    '--label', "com.supabase.cli.project=$probeId",
    '--label', "com.supabase.cli.workdir=$scriptDir",
    $image
  )
  try {
    Invoke-SupabaseCli @('stop', '--project-id', $probeId, '--no-backup', '--workdir', $scriptDir)
    if ($script:supabaseExitCode -ne 0 -or -not (Test-Path -LiteralPath $markerPath)) {
      throw 'Supabase CLI did not use the verified loopback Docker shim.'
    }
    $commands = @(Get-Content -LiteralPath $markerPath)
    $hasPs = $commands -contains 'ps' -or $commands -contains 'container ps'
    $hasScopedPrune = $commands -contains 'container prune'
    if (-not $hasPs -or -not $hasScopedPrune) {
      throw "Supabase CLI Docker shim probe observed only: $($commands -join ', ')."
    }
    $remaining = @(Invoke-Docker @('ps', '-aq', '--filter', "name=^/$probeName$"))
    if ($remaining.Count -gt 0) {
      throw 'Supabase CLI probe did not remove its uniquely named test container.'
    }
  } finally {
    Remove-Item -LiteralPath $markerPath -Force -ErrorAction SilentlyContinue
    $remaining = @(Invoke-Docker @('ps', '-aq', '--filter', "name=^/$probeName$"))
    if ($remaining.Count -gt 0) {
      $null = Invoke-Docker @('rm', '-f', $remaining[0])
    }
  }
}

Push-Location $repoRoot
try {
  Assert-NoUnsafeOverrides
  $configExists = Test-Path -LiteralPath $configPath -PathType Leaf
  $shimSourceExists = Test-Path -LiteralPath $shimSourcePath -PathType Leaf
  if (-not $configExists -or -not $shimSourceExists) {
    throw 'Isolated Supabase configuration or Docker loopback shim source is missing.'
  }
  $null = & node --test (Join-Path $scriptDir 'docker-wrapper.test.cjs')
  if ($LASTEXITCODE -ne 0) { throw 'Docker loopback shim tests failed.' }

  $dockerCommand = Get-Command docker.exe -ErrorAction Stop
  $script:realDocker = $dockerCommand.Source
  Assert-LocalDocker
  Assert-NoProjectArtifacts

  $compilerCandidates = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
  )
  $compiler = $compilerCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
  if (-not $compiler) { throw 'A local .NET Framework C# compiler is required for the Docker loopback shim.' }
  $null = New-Item -ItemType Directory -Path $shimDir
  & $compiler /nologo /target:exe "/out:$shimPath" $shimSourcePath
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $shimPath -PathType Leaf)) {
    throw 'Could not compile the local Docker loopback shim.'
  }
  $nodeCommand = Get-Command node.exe -ErrorAction Stop

  Invoke-SupabaseCli @('--version')
  $versionOutput = $script:supabaseOutput | Out-String
  if ($script:supabaseExitCode -ne 0 -or $versionOutput -notmatch '3\.4\.0') {
    throw 'Supabase CLI version does not match the pinned local test version.'
  }

  $env:PHASE2_REAL_DOCKER_EXE = $script:realDocker
  $env:PHASE2_NODE_EXE = $nodeCommand.Source
  $env:PHASE2_DOCKER_SHIM_SCRIPT = Join-Path $scriptDir 'docker-wrapper.cjs'
  $env:PATH = "$shimDir;$oldPath"
  $env:PHASE2_DOCKER_SHIM_MARKER = $markerPath
  Assert-CliUsesDockerShim
  Remove-Item Env:PHASE2_DOCKER_SHIM_MARKER -ErrorAction SilentlyContinue

  $stackAttempted = $true
  $null = Invoke-Docker @(
    'network', 'create', '--driver', 'bridge',
    '--opt', 'com.docker.network.bridge.host_binding_ipv4=127.0.0.1',
    '--label', "com.supabase.cli.project=$projectId",
    '--label', "com.docker.compose.project=$projectId",
    $networkName
  )
  $networkOptionsJson = Invoke-Docker @(
    'network', 'inspect', '--format',
    '{{json .Options}}',
    $networkName
  )
  $networkOptions = $networkOptionsJson | ConvertFrom-Json
  $ipv6Enabled = (Invoke-Docker @('network', 'inspect', '--format', '{{.EnableIPv6}}', $networkName) | Out-String).Trim()
  $loopbackBinding = $networkOptions.PSObject.Properties['com.docker.network.bridge.host_binding_ipv4'].Value
  if ($ipv6Enabled -cne 'false' -or $loopbackBinding -cne '127.0.0.1') {
    throw 'The isolated Docker network does not enforce loopback host binding with IPv6 disabled.'
  }
  Invoke-SupabaseCli @(
    'start', '--workdir', $scriptDir,
    '--exclude', 'realtime,storage-api,imgproxy,postgres-meta,studio,edge-runtime,logflare,vector,supavisor',
    '--network-id', $networkName
  )
  if ($script:supabaseExitCode -ne 0) {
    $diagnostics = Get-SafeStartupDiagnostics
    $localStates = @(
      foreach ($id in @(Invoke-Docker @('ps', '-aq', '--filter', "name=$projectId"))) {
        Invoke-Docker @(
          'inspect', '--format',
          '{{.Name}}|{{.State.Status}}{{if .State.Health}}|{{.State.Health.Status}}{{end}}',
          $id
        )
      }
    ) -join ', '
    throw "Supabase local startup failed; generated local keys are suppressed. $diagnostics Local container states: $localStates"
  }

  Assert-LoopbackBindings

  foreach ($url in @(
    'http://127.0.0.1:55421/auth/v1/health',
    'http://127.0.0.1:55421/rest/v1/'
  )) {
    $response = Invoke-WebRequest -Uri $url -TimeoutSec 10 -UseBasicParsing
    if ($response.StatusCode -ne 200) { throw 'Local Supabase health check failed.' }
  }

  $mailpitHealthy = $false
  foreach ($containerId in @(Invoke-Docker @('ps', '-q', '--filter', "name=supabase_inbucket_$projectId"))) {
    $health = (Invoke-Docker @('inspect', '--format', '{{.State.Health.Status}}', $containerId) | Out-String).Trim()
    if ($health -ceq 'healthy') { $mailpitHealthy = $true }
  }
  if (-not $mailpitHealthy) { throw 'Local Mailpit container did not report healthy.' }

  $dbContainers = @(Invoke-Docker @('ps', '-q', '--filter', "name=supabase_db_$projectId"))
  if ($dbContainers.Count -ne 1) { throw 'Expected exactly one isolated Supabase PostgreSQL container.' }
  $script:dbContainerId = [string]$dbContainers[0]
  $authProbeId = [guid]::NewGuid().ToString()
  $authProbeSql = "BEGIN; INSERT INTO auth.users (id) VALUES ('$authProbeId'); ROLLBACK;"
  $null = Invoke-Docker @(
    'exec', $dbContainers[0], 'psql', '-X', '-U', 'postgres', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-c', $authProbeSql
  )
  Initialize-SyntheticDatabase
  Invoke-LocalSupabaseFullStackE2E
} finally {
  try {
    if ($stackAttempted -and -not $script:keepStackRunning) { Stop-IsolatedStack }
  } finally {
    $env:PATH = $oldPath
    if ($null -eq $oldDocker) { Remove-Item Env:PHASE2_REAL_DOCKER_EXE -ErrorAction SilentlyContinue }
    else { $env:PHASE2_REAL_DOCKER_EXE = $oldDocker }
    if ($null -eq $oldMarker) { Remove-Item Env:PHASE2_DOCKER_SHIM_MARKER -ErrorAction SilentlyContinue }
    else { $env:PHASE2_DOCKER_SHIM_MARKER = $oldMarker }
    if ($null -eq $oldNode) { Remove-Item Env:PHASE2_NODE_EXE -ErrorAction SilentlyContinue }
    else { $env:PHASE2_NODE_EXE = $oldNode }
    if ($null -eq $oldShimScript) { Remove-Item Env:PHASE2_DOCKER_SHIM_SCRIPT -ErrorAction SilentlyContinue }
    else { $env:PHASE2_DOCKER_SHIM_SCRIPT = $oldShimScript }
    foreach ($name in $fullStackEnvironmentNames) {
      if ($null -eq $oldFullStackEnvironment[$name]) {
        Remove-Item "Env:$name" -ErrorAction SilentlyContinue
      } else {
        [Environment]::SetEnvironmentVariable($name, $oldFullStackEnvironment[$name])
      }
    }
    if (Test-Path -LiteralPath $runWorkDir -PathType Container) {
      Remove-Item -LiteralPath $runWorkDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $markerPath -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $shimDir) {
      Remove-Item -LiteralPath $shimDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
  }
}
