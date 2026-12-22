param(
  [Parameter(Mandatory=$true)]
  [string]$ManifestPath
)

$ErrorActionPreference = 'Stop'

$stagingUrl = [Environment]::GetEnvironmentVariable('STAGING_SUPABASE_URL')
$serviceRoleKey = [Environment]::GetEnvironmentVariable('SUPABASE_SERVICE_ROLE_KEY')
if ([string]::IsNullOrWhiteSpace($stagingUrl) -or [string]::IsNullOrWhiteSpace($serviceRoleKey)) {
  throw 'Set STAGING_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the local process environment.'
}
if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
  throw 'Acceptance identity manifest was not found.'
}

$manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
if ([string]$manifest.environment -cne 'staging') {
  throw 'Cleanup manifest is not for Staging.'
}

$headers = @{
  apikey = $serviceRoleKey
  Authorization = "Bearer $serviceRoleKey"
}

foreach ($user in $manifest.users) {
  if ([string]$user.id -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') {
    throw 'Manifest contains an invalid synthetic Auth user ID.'
  }
  try {
    Invoke-RestMethod -Method Delete -Uri "$($stagingUrl.TrimEnd('/'))/auth/v1/admin/users/$($user.id)" -Headers $headers -TimeoutSec 30 | Out-Null
  } catch {
    $status = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
    if ($status -ne 404) { throw "Synthetic Staging Auth cleanup failed (HTTP $status)." }
  }
}

Write-Output "Cleanup attempted for $($manifest.users.Count) synthetic Staging Auth identities."
