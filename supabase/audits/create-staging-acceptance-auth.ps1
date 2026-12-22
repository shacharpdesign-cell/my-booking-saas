param(
  [Parameter(Mandatory=$true)]
  [string]$RunId
)

$ErrorActionPreference = 'Stop'

$stagingUrl = [Environment]::GetEnvironmentVariable('STAGING_SUPABASE_URL')
$serviceRoleKey = [Environment]::GetEnvironmentVariable('SUPABASE_SERVICE_ROLE_KEY')

if ([string]::IsNullOrWhiteSpace($stagingUrl) -or [string]::IsNullOrWhiteSpace($serviceRoleKey) -or $serviceRoleKey -eq '[SENSITIVE]' -or $serviceRoleKey.Length -lt 32) {
  throw 'Set STAGING_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the local process environment. No credentials are read from arguments or source files.'
}
if ($RunId -notmatch '^accept-[0-9]{14}-[a-f0-9]{8}$') {
  throw 'RunId must match accept-YYYYMMDDHHMMSS-8hex.'
}

$headers = @{
  apikey = $serviceRoleKey
  Authorization = "Bearer $serviceRoleKey"
}

$userSpecs = @(
  @{ key='hair'; email="hair-$RunId@test.invalid" },
  @{ key='beauty'; email="beauty-$RunId@test.invalid" },
  @{ key='fitness'; email="fitness-$RunId@test.invalid" },
  @{ key='isolation'; email="isolation-$RunId@test.invalid" }
)

$users = @()
foreach ($spec in $userSpecs) {
  $passwordBytes = New-Object byte[] 32
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  try { $rng.GetBytes($passwordBytes) } finally { $rng.Dispose() }
  $password = [Convert]::ToHexString($passwordBytes).ToLowerInvariant()
  $payload = @{ email=$spec.email; password=$password; email_confirm=$true } | ConvertTo-Json -Compress
  try {
    $response = Invoke-RestMethod -Method Post -Uri "$($stagingUrl.TrimEnd('/'))/auth/v1/admin/users" -Headers $headers -ContentType 'application/json' -Body $payload -TimeoutSec 30
  } catch {
    $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
    throw "Synthetic Staging Auth user creation failed (HTTP $status)."
  }
  if ([string]$response.id -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') {
    throw 'Synthetic Staging Auth returned an invalid user ID.'
  }
  $users += [ordered]@{ key=$spec.key; id=[string]$response.id; email=$spec.email }
}

$output = [ordered]@{
  runId = $RunId
  environment = 'staging'
  users = $users
}
$outputDir = 'C:\secure-release\staging-acceptance-identities'
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$outputPath = Join-Path $outputDir "$RunId.json"
$output | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $outputPath -Encoding UTF8
Write-Output "Created $($users.Count) synthetic Staging identities."
Write-Output "Manifest: $outputPath"
