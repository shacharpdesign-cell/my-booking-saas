param(
  [switch]$ConfirmStagingAppOrigin
)

$ErrorActionPreference = 'Stop'
$projectRef = 'xcydfltaqgqlfwmhdssd'
$supabaseUrl = $env:STAGING_SUPABASE_URL
$anonKey = $env:STAGING_SUPABASE_ANON_KEY
$appOrigin = $env:STAGING_APP_ORIGIN

if (-not $supabaseUrl -or -not $anonKey -or -not $appOrigin) {
  throw 'Set STAGING_SUPABASE_URL, STAGING_SUPABASE_ANON_KEY, and STAGING_APP_ORIGIN in the local process environment.'
}
if (-not $ConfirmStagingAppOrigin) {
  throw 'Verify the Vercel staging domain in the control plane, then pass -ConfirmStagingAppOrigin.'
}
$parsedSupabaseUrl = [Uri]$supabaseUrl
$parsedAppOrigin = [Uri]$appOrigin
if ($parsedSupabaseUrl.Scheme -ne 'https' -or
    $parsedSupabaseUrl.Host -cne "$projectRef.supabase.co" -or
    $parsedSupabaseUrl.AbsolutePath -ne '/' -or
    $parsedAppOrigin.Scheme -ne 'https' -or
    $parsedAppOrigin.AbsolutePath -ne '/' -or
    $parsedAppOrigin.Query -or $parsedAppOrigin.Fragment) {
  throw 'Staging Supabase URL or app origin failed HTTPS and exact-ref validation.'
}

function Get-RequiredSetting([string]$Name) {
  $value = [Environment]::GetEnvironmentVariable($Name)
  if ([string]::IsNullOrWhiteSpace($value)) { throw "Required local setting is missing: $Name" }
  return $value
}

function Invoke-StageRequest(
  [string]$Method,
  [string]$Uri,
  [string]$Jwt,
  [object]$Body
) {
  $headers = @{ apikey = $anonKey }
  if ($Jwt) { $headers.Authorization = "Bearer $Jwt" }
  try {
    $request = @{
      Method = $Method
      Uri = $Uri
      Headers = $headers
      TimeoutSec = 20
      ErrorAction = 'Stop'
    }
    if ($null -ne $Body) {
      $request.ContentType = 'application/json'
      $request.Body = ConvertTo-Json -InputObject $Body -Compress -Depth 5
    }
    $data = Invoke-RestMethod @request
    return [pscustomobject]@{ Status = 200; Data = $data }
  } catch {
    $status = 0
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
      $status = [int]$_.Exception.Response.StatusCode
    }
    if ($status -eq 0) { throw 'Staging request failed; response details and credentials were suppressed.' }
    return [pscustomobject]@{ Status = $status; Data = $null }
  }
}

function Assert-Pass([string]$Name, [bool]$Condition) {
  if (-not $Condition) { throw "FAIL staging read-only check: $Name" }
  Write-Output "PASS $Name"
}

$owners = @(
  [pscustomobject]@{
    Label = 'owner A'
    Jwt = Get-RequiredSetting 'STAGING_OWNER_A_JWT'
    Id = Get-RequiredSetting 'STAGING_OWNER_A_ID'
    Slug = Get-RequiredSetting 'STAGING_OWNER_A_SLUG'
  },
  [pscustomobject]@{
    Label = 'owner B'
    Jwt = Get-RequiredSetting 'STAGING_OWNER_B_JWT'
    Id = Get-RequiredSetting 'STAGING_OWNER_B_ID'
    Slug = Get-RequiredSetting 'STAGING_OWNER_B_SLUG'
  },
  [pscustomobject]@{
    Label = 'platform admin'
    Jwt = Get-RequiredSetting 'STAGING_ADMIN_JWT'
    Id = Get-RequiredSetting 'STAGING_ADMIN_ID'
    Slug = ''
  }
)
foreach ($account in $owners) {
  if ($account.Id -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') {
    throw "Invalid staging fixture user ID for $($account.Label)."
  }
}
if ($owners[0].Id -eq $owners[1].Id -or $owners[0].Id -eq $owners[2].Id -or
    $owners[1].Id -eq $owners[2].Id -or $owners[0].Slug -eq $owners[1].Slug -or
    $owners[0].Slug -notmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$' -or
    $owners[1].Slug -notmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') {
  throw 'Staging test accounts must be distinct and use distinct valid fixture slugs.'
}

$base = $parsedSupabaseUrl.AbsoluteUri.TrimEnd('/')
$settings = Invoke-StageRequest 'GET' "$base/auth/v1/settings" '' $null
Assert-Pass 'Auth settings are reachable' ($settings.Status -eq 200)
Assert-Pass 'email confirmation is enabled' ($settings.Data.mailer_autoconfirm -eq $false)

foreach ($account in $owners) {
  $user = Invoke-StageRequest 'GET' "$base/auth/v1/user" $account.Jwt $null
  $confirmed = $user.Status -eq 200 -and $user.Data.id -eq $account.Id `
    -and ($user.Data.email_confirmed_at -or $user.Data.confirmed_at)
  Assert-Pass "$($account.Label) JWT identifies a confirmed staging user" ([bool]$confirmed)
}

$anonymousProfile = Invoke-StageRequest 'GET' `
  "$base/rest/v1/profiles?select=id&id=eq.$($owners[0].Id)" '' $null
Assert-Pass 'anonymous profile read is denied or returns no rows' `
  ($anonymousProfile.Status -in @(200, 401, 403) -and @($anonymousProfile.Data).Count -eq 0)

foreach ($index in 0, 1) {
  $account = $owners[$index]
  $foreign = $owners[1 - $index]
  $own = Invoke-StageRequest 'GET' `
    "$base/rest/v1/profiles?select=id,slug,business_status&id=eq.$($account.Id)" `
    $account.Jwt $null
  $ownRows = @($own.Data)
  Assert-Pass "$($account.Label) reads only its own expected profile" `
    ($own.Status -eq 200 -and $ownRows.Count -eq 1 `
      -and $ownRows[0].id -eq $account.Id -and $ownRows[0].slug -eq $account.Slug)

  $foreignRead = Invoke-StageRequest 'GET' `
    "$base/rest/v1/profiles?select=id&id=eq.$($foreign.Id)" $account.Jwt $null
  Assert-Pass "$($account.Label) cannot read the other tenant profile" `
    ($foreignRead.Status -eq 200 -and @($foreignRead.Data).Count -eq 0)

  $adminCheck = Invoke-StageRequest 'POST' "$base/rest/v1/rpc/platform_admin_check" `
    $account.Jwt @{}
  Assert-Pass "$($account.Label) is not a platform admin" `
    ($adminCheck.Status -eq 200 -and $adminCheck.Data -eq $false)

  $adminList = Invoke-StageRequest 'POST' "$base/rest/v1/rpc/platform_admin_list_businesses" `
    $account.Jwt @{ p_limit = 1; p_offset = 0 }
  Assert-Pass "$($account.Label) cannot list platform businesses" `
    ($adminList.Status -in @(400, 401, 403))
}

$adminCheck = Invoke-StageRequest 'POST' "$base/rest/v1/rpc/platform_admin_check" `
  $owners[2].Jwt @{}
Assert-Pass 'platform-admin JWT is recognized only by the admin check' `
  ($adminCheck.Status -eq 200 -and $adminCheck.Data -eq $true)

foreach ($method in 'GET', 'POST', 'PATCH') {
  try {
    $request = @{
      Method = $method
      Uri = "$($parsedAppOrigin.AbsoluteUri.TrimEnd('/'))/api/admin/businesses"
      TimeoutSec = 20
      ErrorAction = 'Stop'
    }
    if ($method -ne 'GET') {
      $request.ContentType = 'application/json'
      $request.Body = '{}'
    }
    Invoke-WebRequest @request | Out-Null
    $status = 200
  } catch {
    $status = 0
    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
      $status = [int]$_.Exception.Response.StatusCode
    }
  }
  Assert-Pass "staging admin API rejects unauthenticated $method" ($status -eq 401)
}

Write-Output 'UNVERIFIED email confirmation round-trip: requires a separately authorized disposable signup and mailbox.'
Write-Output 'UNVERIFIED Vercel ingress/rate-limit: use the separately gated write test; this script made no application writes.'
