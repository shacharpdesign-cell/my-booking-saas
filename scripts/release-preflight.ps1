param([switch]$IncludeHostedCheck)

$ErrorActionPreference = 'Stop'
Set-Location (Resolve-Path (Join-Path $PSScriptRoot '..'))

function Assert-Command([string]$Name) {
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
    throw "Missing required command: $Name"
  }
}

Assert-Command node
Assert-Command npm
Assert-Command npx
Assert-Command docker

if (-not (Test-Path -LiteralPath 'node_modules\.bin\playwright.cmd' -PathType Leaf)) {
  throw 'Missing local Playwright executable under node_modules/.bin.'
}

$dockerInfo = docker info --format '{{.ServerVersion}}' 2>&1
if ($LASTEXITCODE -ne 0) { throw 'Docker daemon is unavailable.' }

foreach ($port in @(55421,55422,55424,3188)) {
  $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
  if ($listeners.Count -eq 0) {
    throw "Required loopback service port $port is not listening."
  }
  $foreign = @($listeners | Where-Object { $_.LocalAddress -notmatch '^(127\.0\.0\.1|::1)$' })
  if ($foreign.Count -gt 0) { throw "Port $port is not loopback-only." }
}

try {
  $auth = Invoke-RestMethod -Uri 'http://127.0.0.1:55421/auth/v1/health' -TimeoutSec 5
  if (-not $auth) { throw 'Empty Auth health response.' }
} catch {
  throw 'Local Supabase Auth health check failed.'
}

try {
  $rest = Invoke-WebRequest -Uri 'http://127.0.0.1:55421/rest/v1/' -TimeoutSec 5 -UseBasicParsing
  if ($rest.StatusCode -ne 200) { throw 'Unexpected PostgREST status.' }
} catch {
  throw 'Local Supabase/PostgREST health check failed.'
}

try {
  $app = Invoke-WebRequest -Uri 'http://127.0.0.1:3188/' -TimeoutSec 5 -UseBasicParsing
  if ($app.StatusCode -ne 200) { throw 'Unexpected application status.' }
} catch {
  throw 'The isolated application at http://127.0.0.1:3188 is unavailable.'
}

if ($IncludeHostedCheck) {
  throw 'Hosted read-only checks are intentionally not performed by this preflight.'
}

Write-Output 'PASS: release preflight'
Write-Output '  Docker server: available'
Write-Output '  App: http://127.0.0.1:3188'
Write-Output '  Supabase: http://127.0.0.1:55421'
Write-Output '  PostgreSQL: 127.0.0.1:55422'
Write-Output '  Playwright: local executable available'
