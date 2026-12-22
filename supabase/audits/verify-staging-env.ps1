param()

$ErrorActionPreference = 'Stop'
$projectRef = 'xcydfltaqgqlfwmhdssd'

function Require-Value([string]$Name) {
  $value = [Environment]::GetEnvironmentVariable($Name)
  if ([string]::IsNullOrWhiteSpace($value) -or $value -match '^<.*>$') {
    throw "Required staging environment value is missing or remains a placeholder: $Name"
  }
  return $value
}

$supabaseUrl = [Uri](Require-Value 'NEXT_PUBLIC_SUPABASE_URL')
$anonKey = Require-Value 'NEXT_PUBLIC_SUPABASE_ANON_KEY'
$serviceKey = Require-Value 'SUPABASE_SERVICE_ROLE_KEY'
$appBaseUrl = [Uri](Require-Value 'APP_BASE_URL')
$stagingAppOrigin = [Uri](Require-Value 'STAGING_APP_ORIGIN')
$databaseUrl = [Uri](Require-Value 'BOOKING_DATABASE_URL')
$caBase64 = Require-Value 'BOOKING_DATABASE_CA'
$rateLimitSecret = Require-Value 'BOOKING_RATE_LIMIT_SECRET'

if ($supabaseUrl.Scheme -ne 'https' -or
    $supabaseUrl.Host -cne "$projectRef.supabase.co" -or
    $appBaseUrl.Scheme -ne 'https' -or
    $appBaseUrl.AbsolutePath -ne '/' -or $appBaseUrl.Query -or $appBaseUrl.Fragment) {
  throw 'Supabase URL or APP_BASE_URL is not an approved HTTPS staging endpoint.'
}
if ($stagingAppOrigin.Scheme -ne 'https' -or
    $stagingAppOrigin.AbsolutePath -ne '/' -or $stagingAppOrigin.Query -or
    $stagingAppOrigin.Fragment -or $stagingAppOrigin.Host -cne $appBaseUrl.Host) {
  throw 'STAGING_APP_ORIGIN and APP_BASE_URL must use the same verified HTTPS staging host.'
}
if ($serviceKey -ceq $anonKey) {
  throw 'Server service-role key and browser anon key must be distinct.'
}
if ($databaseUrl.Scheme -notin @('postgres:', 'postgresql:') -or
    $databaseUrl.Host -cne "db.$projectRef.supabase.co" -or
    $databaseUrl.Port -ne 5432 -or
    $databaseUrl.AbsolutePath -cne '/postgres' -or
    [Uri]::UnescapeDataString($databaseUrl.UserInfo.Split(':')[0]) -cne 'booking_api' -or
    [Uri]::UnescapeDataString(($databaseUrl.UserInfo -split ':', 2)[1]) -eq '' -or
    $databaseUrl.Query -notmatch '(^|&)sslmode=verify-full(&|$)') {
  throw 'Booking database URL must target the staging direct endpoint with booking_api, credentials, and verify-full TLS.'
}
if ($rateLimitSecret.Length -lt 32) {
  throw 'BOOKING_RATE_LIMIT_SECRET must contain at least 32 characters.'
}

try {
  $certificateBytes = [Convert]::FromBase64String($caBase64)
  $certificate = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList @(,$certificateBytes)
  $constraints = @($certificate.Extensions | Where-Object {
    $_ -is [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]
  })
  if (
    $constraints.Count -eq 0 -or
    -not $constraints[0].CertificateAuthority -or
    $certificate.NotAfter -le (Get-Date)
  ) {
    throw 'Certificate is not a currently valid CA certificate.'
  }
} catch {
  throw 'BOOKING_DATABASE_CA is not a valid, currently valid CA certificate.'
}

if ($env:PILOT_MAINTENANCE_MODE -cne 'true') {
  throw 'Set PILOT_MAINTENANCE_MODE=true until staging schema and smoke postflight gates are accepted.'
}

Write-Output 'PASS public Supabase URL targets the staging ref over HTTPS.'
Write-Output 'PASS browser anon and server service-role keys are distinct; values were not displayed.'
Write-Output 'PASS application base URL uses HTTPS; hostname was not displayed.'
Write-Output 'PASS restricted booking DB URL targets the staging direct database with verify-full TLS.'
Write-Output 'PASS configured CA is a currently valid CA certificate.'
Write-Output 'PASS rate-limit secret length and maintenance-mode deployment gate.'
