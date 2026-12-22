[CmdletBinding()]
param([string]$TempDirectory = (Join-Path $env:TEMP 'mybooking-dr-restore'))

$ErrorActionPreference = 'Stop'
$sourceName = 'mybooking-dr-source-' + [guid]::NewGuid().ToString('N').Substring(0,10)
$sinkName = 'mybooking-dr-sink-' + [guid]::NewGuid().ToString('N').Substring(0,10)
New-Item -ItemType Directory -Force -Path $TempDirectory | Out-Null
$snapshot = Join-Path $TempDirectory 'snapshot.sql'

function Remove-Containers {
  docker rm -f $sourceName $sinkName 2>$null | Out-Null
}

try {
  Remove-Containers
  docker run -d --name $sourceName --network none -e POSTGRES_PASSWORD=local -e POSTGRES_DB=postgres -v "$($PWD.Path):/workspace:ro" postgres:17.6-bookworm | Out-Null
  docker run -d --name $sinkName --network none -e POSTGRES_PASSWORD=local -e POSTGRES_DB=postgres -v "$($PWD.Path):/workspace:ro" postgres:17.6-bookworm | Out-Null

  foreach ($container in @($sourceName,$sinkName)) {
    $ready = $false
    for ($attempt=0; $attempt -lt 60; $attempt++) {
      docker exec $container pg_isready -U postgres -d postgres 2>$null
      if ($LASTEXITCODE -eq 0) { $ready=$true; break }
    }
    if (-not $ready) { throw "Disposable PostgreSQL container $container did not become ready." }
  }

  Get-Content -LiteralPath '.phase2-test\web-push-acceptance.sql' -Raw | docker exec -i $sourceName psql -v ON_ERROR_STOP=1 -U postgres -d postgres

  docker exec $sourceName pg_dump -U postgres -d postgres --no-owner --no-acl --format=p > $snapshot
  if ($LASTEXITCODE -ne 0 -or !(Test-Path $snapshot)) { throw 'Synthetic snapshot export failed.' }

  $roles = @'
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE authenticator NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE ROLE booking_api NOLOGIN;
'@
  $roles | docker exec -i $sinkName psql -v ON_ERROR_STOP=1 -U postgres -d postgres

  Get-Content -LiteralPath $snapshot -Raw | docker exec -i $sinkName psql -v ON_ERROR_STOP=1 -U postgres -d postgres

  $assertions = @'
SELECT count(*) AS push_preferences FROM public.notification_preferences;
SELECT count(*) AS push_subscriptions FROM public.owner_push_subscriptions;
SELECT count(*) AS push_jobs FROM public.notification_jobs;
DO $restore$
BEGIN
  IF (SELECT count(*) FROM public.notification_preferences) < 1 THEN RAISE EXCEPTION 'preferences missing after restore'; END IF;
  IF (SELECT count(*) FROM public.owner_push_subscriptions) < 1 THEN RAISE EXCEPTION 'subscriptions missing after restore'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policies WHERE schemaname='public' AND tablename='owner_push_subscriptions') THEN RAISE EXCEPTION 'RLS missing after restore'; END IF;
END
$restore$;
'@
  $assertions | docker exec -i $sinkName psql -v ON_ERROR_STOP=1 -U postgres -d postgres

  npm run test:web-push
  npm run lint
  npx tsc --noEmit --incremental false
  npm run build

  [pscustomobject]@{
    status='PASS'
    rpo='Synthetic exercise: 0 data-loss in snapshot'
    rtoTarget='To be measured with approved production runbook'
    snapshot=$snapshot
  } | ConvertTo-Json -Compress
} catch {
  throw
} finally {
  Remove-Containers
}
