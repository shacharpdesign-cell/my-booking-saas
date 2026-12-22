$ErrorActionPreference = 'Stop'
$container = 'booking-schema-export-role-pg176'
$image = 'postgres:17.6-bookworm'
$createSql = Join-Path $PSScriptRoot 'create-production-schema-export-role.sql'
$verifySql = Join-Path $PSScriptRoot 'verify-production-schema-export-role.sql'
$exportGateSql = Join-Path $PSScriptRoot 'schema_export_gate.sql'
$cleanupSql = Join-Path $PSScriptRoot 'revoke-production-schema-export-role.sql'
$created = $false

function Assert-DockerCommandFails([string[]]$Arguments, [string]$FailureMessage) {
  $result = Invoke-DockerCapture $Arguments
  if ($result.ExitCode -eq 0) { throw $FailureMessage }
}

function Invoke-DockerCapture([string[]]$Arguments) {
  $previousPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = & docker exec $container @Arguments 2>&1
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previousPreference
  }
  [pscustomobject]@{
    ExitCode = $exitCode
    Output = (@($output) | ForEach-Object { $_.ToString() }) -join "`n"
  }
}

try {
  $existing = @(& docker ps -a --filter "name=^/$container$" --format '{{.Names}}')
  if ($LASTEXITCODE -ne 0) { throw 'Unable to inspect Docker container state.' }
  if ($existing.Count -gt 0) {
    throw "Refusing to reuse existing test container: $container"
  }

  & docker run --detach --name $container --env POSTGRES_PASSWORD=local-only-test `
    --publish 127.0.0.1:55439:5432 $image | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Unable to start disposable PostgreSQL 17.6.' }
  $created = $true

  $ready = $false
  for ($attempt = 0; $attempt -lt 30; $attempt++) {
    & docker exec $container pg_isready -U postgres -d postgres *> $null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    Start-Sleep -Seconds 1
  }
  if (-not $ready) { throw 'Disposable PostgreSQL did not become ready.' }

  $fixture = @'
CREATE SCHEMA phase2_private;
CREATE TABLE public.export_fixture (id integer PRIMARY KEY, private_value text NOT NULL);
INSERT INTO public.export_fixture VALUES (1, 'must-not-be-dumped');
CREATE TABLE phase2_private.private_fixture (id integer PRIMARY KEY);
CREATE ROLE export_writer NOLOGIN;
CREATE ROLE booking_executor NOLOGIN;
CREATE FUNCTION public.fixture_definer_write() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $fn$ BEGIN INSERT INTO public.export_fixture VALUES (2, 'indirect'); END $fn$;
GRANT EXECUTE ON FUNCTION public.fixture_definer_write() TO PUBLIC;
'@
  $fixture | & docker exec -i $container psql -X -U postgres -d postgres -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) { throw 'Unable to initialize disposable fixture.' }
  $roleAbsent = & docker exec $container psql -X -U postgres -d postgres `
    -v ON_ERROR_STOP=1 -A -t -c `
    "SELECT NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'booking_schema_export_ro');"
  if ($LASTEXITCODE -ne 0 -or $roleAbsent.Trim() -ne 't') {
    throw 'Test role existed unexpectedly before setup.'
  }

  Get-Content -LiteralPath $createSql -Raw |
    & docker exec -i $container psql -X -U postgres -d postgres `
      -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) { throw 'Role provisioning SQL failed in disposable PostgreSQL.' }

  $gate = Get-Content -LiteralPath $exportGateSql -Raw |
    & docker exec -i $container psql -X -U booking_schema_export_ro -d postgres `
      -v ON_ERROR_STOP=1 -A -t -q
  if ($LASTEXITCODE -ne 0 -or $gate.Trim() -ne 'BLOCKED|tls') {
    throw "Production export gate did not fail closed on local non-TLS connection: $($gate -join ' ')"
  }
  Write-Output 'PASS production export gate parses and blocks a non-TLS session before export.'

  $audit = Get-Content -LiteralPath $verifySql -Raw |
    & docker exec -i $container psql -X -U postgres -d postgres `
      -v ON_ERROR_STOP=1 -A -t -q
  if ($LASTEXITCODE -ne 0 -or
      $null -eq $audit -or
      $audit.Trim() -notmatch '^BLOCKED\|effective_privileges$') {
    throw "Privilege audit unexpected result: $($audit -join ' ')"
  }
  Write-Output 'PASS privilege audit detects a PUBLIC SECURITY DEFINER write path.'

  Assert-DockerCommandFails @(
    'psql', '-X', '-U', 'booking_schema_export_ro', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-c',
    "INSERT INTO public.export_fixture VALUES (3, 'blocked');"
  ) 'Direct table write unexpectedly succeeded.'
  Write-Output 'PASS direct INSERT is denied to export login.'

  Assert-DockerCommandFails @(
    'psql', '-X', '-U', 'booking_schema_export_ro', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-c', 'SELECT count(*) FROM public.export_fixture;'
  ) 'Row SELECT unexpectedly succeeded without data-read grants.'
  Write-Output 'PASS row SELECT is denied before any data-read privilege is granted.'

  Assert-DockerCommandFails @(
    'psql', '-X', '-U', 'booking_schema_export_ro', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-c', 'SET ROLE export_writer;'
  ) 'SET ROLE escalation unexpectedly succeeded.'
  Write-Output 'PASS SET ROLE escalation is denied.'

  $definerWrite = & docker exec $container psql -X -U booking_schema_export_ro -d postgres `
    -v ON_ERROR_STOP=1 -A -t `
    -c 'SET default_transaction_read_only = off' `
    -c 'BEGIN READ WRITE; SELECT public.fixture_definer_write(); COMMIT;'
  if ($LASTEXITCODE -ne 0) {
    throw 'The local SECURITY DEFINER write-path challenge did not execute as expected.'
  }
  $rowCount = & docker exec $container psql -X -U postgres -d postgres `
    -v ON_ERROR_STOP=1 -A -t -c 'SELECT count(*) FROM public.export_fixture;'
  if ($LASTEXITCODE -ne 0 -or $rowCount.Trim() -ne '2') {
    throw 'The SECURITY DEFINER write-path challenge did not confirm the write.'
  }
  Write-Output 'PASS challenge proves read-only session settings do not replace privilege review.'

  & docker exec $container psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 `
    -c 'REVOKE EXECUTE ON FUNCTION public.fixture_definer_write() FROM PUBLIC;' *> $null
  if ($LASTEXITCODE -ne 0) { throw 'Unable to remove the local unsafe fixture grant.' }
  & docker exec $container psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 `
    -c 'GRANT USAGE ON SCHEMA public, phase2_private TO booking_schema_export_ro;' *> $null
  if ($LASTEXITCODE -ne 0) { throw 'Unable to grant local schema metadata access.' }
  Assert-DockerCommandFails @(
    'psql', '-X', '-U', 'booking_schema_export_ro', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-c', 'SELECT public.fixture_definer_write();'
  ) 'SECURITY DEFINER call unexpectedly succeeded after its PUBLIC grant was removed.'
  Write-Output 'PASS SECURITY DEFINER function is no longer callable after revocation.'

  $audit = Get-Content -LiteralPath $verifySql -Raw |
    & docker exec -i $container psql -X -U postgres -d postgres `
      -v ON_ERROR_STOP=1 -A -t -q
  if ($LASTEXITCODE -ne 0 -or $audit.Trim() -notmatch '^PASS\|') {
    throw 'Privilege audit did not pass after removing the unsafe PUBLIC definer grant.'
  }
  Write-Output 'PASS privilege audit accepts role after unsafe PUBLIC definer grant is removed.'

  & docker exec $container psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 `
    -c 'GRANT REFERENCES ON TABLE public.export_fixture, phase2_private.private_fixture TO booking_schema_export_ro;' *> $null
  if ($LASTEXITCODE -ne 0) { throw 'Unable to grant the local metadata-lock privilege.' }
  $audit = Get-Content -LiteralPath $verifySql -Raw |
    & docker exec -i $container psql -X -U postgres -d postgres `
      -v ON_ERROR_STOP=1 -A -t -q
  if ($LASTEXITCODE -ne 0 -or $null -eq $audit -or
      $audit.Trim() -notmatch '^BLOCKED\|effective_privileges$') {
    throw 'Privilege audit failed to reject the added REFERENCES privilege.'
  }
  Write-Output 'PASS role audit rejects privilege additions not in the least-privilege profile.'
  Assert-DockerCommandFails @(
    'psql', '-X', '-U', 'booking_schema_export_ro', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-c',
    "INSERT INTO public.export_fixture VALUES (3, 'blocked');"
  ) 'REFERENCES privilege unexpectedly allowed INSERT.'
  Write-Output 'PASS REFERENCES does not grant INSERT or row SELECT.'

  $noSelectDump = Invoke-DockerCapture @(
    'pg_dump', '-U', 'booking_schema_export_ro', '-d', 'postgres',
    '--format=plain', '--schema-only', '--schema=public',
    '--schema=phase2_private', '--exclude-extension=*',
    '--file=/tmp/export-schema-no-select.sql'
  )
  if ($noSelectDump.ExitCode -eq 0 -or
      $noSelectDump.Output -notmatch 'permission denied for table' -or
      $noSelectDump.Output -notmatch 'LOCK TABLE') {
    throw 'Expected schema-only pg_dump to fail without SELECT table privileges.'
  }
  Write-Output 'PASS REFERENCES-only grants are insufficient for pg_dump ACCESS SHARE locks.'

  & docker exec $container psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 `
    -c 'GRANT SELECT ON TABLE public.export_fixture, phase2_private.private_fixture TO booking_schema_export_ro;' *> $null
  if ($LASTEXITCODE -ne 0) { throw 'Unable to grant local SELECT for the positive dump test.' }

  & docker exec $container pg_dump -U booking_schema_export_ro -d postgres `
    --format=plain --schema-only --schema=public --schema=phase2_private `
    --exclude-extension='*' --file=/tmp/export-schema.sql
  if ($LASTEXITCODE -ne 0) {
    throw 'Schema-only pg_dump failed after temporary local SELECT grants.'
  }
  $containsPublic = Invoke-DockerCapture @(
    'grep', '-Fq', 'CREATE TABLE public.export_fixture', '/tmp/export-schema.sql'
  )
  $containsPrivate = Invoke-DockerCapture @(
    'grep', '-Fq', 'CREATE TABLE phase2_private.private_fixture', '/tmp/export-schema.sql'
  )
  if ($containsPublic.ExitCode -ne 0 -or $containsPrivate.ExitCode -ne 0) {
    throw 'Schema-only dump omitted one of the tested schemas.'
  }
  $dataDump = Invoke-DockerCapture @(
    'grep', '-Fq', 'must-not-be-dumped', '/tmp/export-schema.sql'
  )
  if ($dataDump.ExitCode -eq 0) {
    throw 'Schema-only dump included fixture row content.'
  }
  Write-Output 'PASS PostgreSQL 17.6 pg_dump captured both schemas and omitted fixture rows.'

  $rowCount = & docker exec $container psql -X -U booking_schema_export_ro -d postgres `
    -v ON_ERROR_STOP=1 -A -t -c 'SELECT count(*) FROM public.export_fixture;'
  if ($LASTEXITCODE -ne 0 -or $rowCount.Trim() -ne '2') {
    throw 'Temporary SELECT grants did not expose table rows in the local test.'
  }
  Write-Output 'PASS SELECT required for pg_dump also allows reading table data.'

  Get-Content -LiteralPath $cleanupSql -Raw |
    & docker exec -i $container psql -X -U postgres -d postgres `
      -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) { throw 'Role cleanup SQL failed in disposable PostgreSQL.' }
  $roleAbsent = & docker exec $container psql -X -U postgres -d postgres `
    -v ON_ERROR_STOP=1 -A -t -c `
    "SELECT NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'booking_schema_export_ro');"
  if ($LASTEXITCODE -ne 0 -or $roleAbsent.Trim() -ne 't') {
    throw 'Role cleanup did not remove the temporary login.'
  }
  Write-Output 'PASS cleanup revokes the target grant and drops only the dedicated export login.'
} finally {
  if ($created) {
    & docker rm --force $container | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Error 'Failed to remove named disposable test container.' }
  }
}
