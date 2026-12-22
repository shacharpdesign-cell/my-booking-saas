param(
  [switch]$AllowEphemeralRateLimitWrites,
  [switch]$ConfirmStagingAppOrigin
)

$ErrorActionPreference = 'Stop'
if (-not $AllowEphemeralRateLimitWrites) {
  throw 'This test writes disposable rate-limit counters. Pass -AllowEphemeralRateLimitWrites only during an approved staging test window.'
}
if (-not $ConfirmStagingAppOrigin) {
  throw 'Verify the Vercel staging domain in the control plane, then pass -ConfirmStagingAppOrigin.'
}
$projectRef = 'xcydfltaqgqlfwmhdssd'
$supabaseUrl = $env:STAGING_SUPABASE_URL
$appOrigin = $env:STAGING_APP_ORIGIN
$slug = $env:STAGING_RATE_LIMIT_TEST_SLUG
if (-not $supabaseUrl -or -not $appOrigin -or -not $slug) {
  throw 'Set STAGING_SUPABASE_URL, STAGING_APP_ORIGIN, and STAGING_RATE_LIMIT_TEST_SLUG locally.'
}
$supabase = [Uri]$supabaseUrl
$origin = [Uri]$appOrigin
if ($supabase.Scheme -ne 'https' -or $supabase.Host -cne "$projectRef.supabase.co" -or
    $origin.Scheme -ne 'https' -or $origin.AbsolutePath -ne '/' -or
    $origin.Query -or $origin.Fragment -or
    $slug -notmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') {
  throw 'Refusing rate-limit test: staging target validation failed.'
}
if ($env:STAGING_RATE_LIMIT_FIXTURE_APPROVED -cne 'yes') {
  throw 'Set STAGING_RATE_LIMIT_FIXTURE_APPROVED=yes only after confirming the slug is a disposable staging salon fixture.'
}

$endpoint = "$($origin.AbsoluteUri.TrimEnd('/'))/api/bookings"
$date = (Get-Date).ToUniversalTime().AddDays(30).ToString('yyyy-MM-dd')
$waitSeconds = 62 - (Get-Date).Second
Write-Output "Waiting $waitSeconds seconds for a fresh minute bucket before the approved disposable test."
Start-Sleep -Seconds $waitSeconds
$results = @()
for ($index = 1; $index -le 6; $index++) {
  $spoofedIp = "192.0.2.$index"
  try {
    $response = Invoke-WebRequest -Method POST -Uri $endpoint -TimeoutSec 20 `
      -ContentType 'application/json' `
      -Headers @{ 'X-Forwarded-For' = $spoofedIp } `
      -Body (@{
        slug = $slug
        serviceId = '00000000-0000-4000-8000-000000000001'
        localDate = $date
        localStart = '12:00'
        customerName = 'Disposable staging rate-limit probe'
        phone = 'invalid'
      } | ConvertTo-Json -Compress)
    $results += [int]$response.StatusCode
  } catch {
    $status = 0
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
      $status = [int]$_.Exception.Response.StatusCode
    }
    $results += $status
  }
}
$limited = @($results | Where-Object { $_ -eq 429 }).Count
$unexpected = @($results | Where-Object { $_ -notin @(400, 429) })
if ($limited -ne 1 -or $unexpected.Count -ne 0) {
  throw 'Ingress/rate-limit result failed. Inspect only sanitized platform logs; do not print request headers or secrets.'
}
Write-Output 'PASS six requests with distinct spoofed forwarding headers shared the trusted ingress rate-limit bucket.'
Write-Output 'PASS no booking, customer, or registration was created; invalid phone input was rejected after rate limiting.'
Write-Output 'NOTE the database rate-limit counters were written and expire according to the deployed limiter policy.'
