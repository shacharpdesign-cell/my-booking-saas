[CmdletBinding()]
param(
  [string]$Owner = 'shacharpdesign-cell',
  [string]$Repository = 'my-booking-saas-backup',
  [string]$RemoteName = 'private-backup',
  [string]$ExpectedBranch = 'checkpoint/morning-billing-20261222',
  [string]$ExpectedSha = 'cd68c8af6960f55ab49d2c37cadb2e0c43ecb3aa'
)

$ErrorActionPreference = 'Stop'

function Get-GitHubCredential {
  $input = "protocol=https`nhost=github.com`n`n"
  $result = $input | git credential fill 2>$null
  if ($LASTEXITCODE -ne 0) { return $null }
  foreach ($line in $result) {
    if ($line -like 'password=*') { return ($line.Substring('password='.Length)) }
  }
  return $null
}

$credential = Get-GitHubCredential
if (-not $credential) {
  throw 'FAIL_CLOSED: authenticated GitHub credential unavailable.'
}

try {
  $headers = @{ Authorization = "Bearer $credential"; Accept = 'application/vnd.github+json'; 'User-Agent' = 'MyBooking-Backup-Verification' }
  $repoInfo = Invoke-RestMethod -Uri "https://api.github.com/repos/$Owner/$Repository" -Headers $headers -Method Get
} catch {
  throw 'FAIL_CLOSED: private repository visibility could not be confirmed.'
} finally {
  Remove-Variable credential -ErrorAction SilentlyContinue
}

if ($repoInfo.private -ne $true) {
  throw 'FAIL_CLOSED: backup repository is not private.'
}

$remoteUrl = git remote get-url $RemoteName
if ($LASTEXITCODE -ne 0 -or $remoteUrl -notmatch [regex]::Escape("$Owner/$Repository.git")) {
  throw 'FAIL_CLOSED: private backup remote is not configured.'
}

git ls-remote $RemoteName "refs/heads/$ExpectedBranch" | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'FAIL_CLOSED: private backup remote is unreachable.' }

$line = git ls-remote $RemoteName "refs/heads/$ExpectedBranch"
$remoteSha = ($line -split '\s+')[0]
if ($remoteSha -ne $ExpectedSha) {
  throw "FAIL_CLOSED: remote SHA mismatch. expected=$ExpectedSha actual=$remoteSha"
}

[pscustomobject]@{
  status = 'PASS'
  repository = "$Owner/$Repository"
  private = $true
  remote = $RemoteName
  branch = $ExpectedBranch
  sha = $remoteSha
} | ConvertTo-Json -Compress
