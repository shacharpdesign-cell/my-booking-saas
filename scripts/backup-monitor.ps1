[CmdletBinding()]
param([string]$LogDirectory = (Join-Path $env:TEMP 'mybooking-backup-monitor'))

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $LogDirectory | Out-Null
$log = Join-Path $LogDirectory 'backup-status.jsonl'
$started = (Get-Date).ToUniversalTime().ToString('o')

try {
  $verification = & "$PSScriptRoot\verify-private-backup.ps1" -ExpectedBranch 'checkpoint/dr-foundation-20261222'
  $record = [ordered]@{
    timestamp=$started
    status='success'
    verification=($verification | ConvertFrom-Json)
  }
  ($record | ConvertTo-Json -Compress -Depth 5) | Add-Content -LiteralPath $log
  $verification
} catch {
  $record = [ordered]@{
    timestamp=$started
    status='failure'
    error=$_.Exception.Message
  }
  ($record | ConvertTo-Json -Compress -Depth 5) | Add-Content -LiteralPath $log
  Write-Error $_.Exception.Message
}
