[CmdletBinding()]
param([string]$LogDirectory = (Join-Path $env:TEMP 'mybooking-staging-backup-monitor'))

$ErrorActionPreference='Stop'
New-Item -ItemType Directory -Force -Path $LogDirectory|Out-Null
$statusLog=Join-Path $LogDirectory 'staging-backup-status.jsonl'
$alertLog=Join-Path $LogDirectory 'staging-backup-alerts.jsonl'

try{
  $configPath=Join-Path $env:LOCALAPPDATA 'MyBooking\backup\staging-backup.xml'
  if(-not (Test-Path -LiteralPath $configPath)){throw 'Secure Staging backup configuration missing.'}
  $latest=Get-ChildItem -LiteralPath ([string](Import-Clixml -LiteralPath $configPath).IndependentBackupDirectory) -Directory -ErrorAction SilentlyContinue|
    Sort-Object Name -Descending|Select-Object -First 1
  if(-not $latest){throw 'No backup run found.'}
  $manifest=Join-Path $latest.FullName 'manifest.json'
  if(-not (Test-Path -LiteralPath $manifest)){throw 'Latest backup manifest missing.'}
  $age=(Get-Date).ToUniversalTime()-$latest.CreationTimeUtc
  if($age.TotalHours -gt 26){throw 'Latest Staging backup is older than 26 hours.'}
  $record=@{timestamp=(Get-Date).ToUniversalTime().ToString('o');status='success';run=$latest.Name}
  ($record|ConvertTo-Json -Compress)|Add-Content -LiteralPath $statusLog -Encoding UTF8
  $record|ConvertTo-Json -Compress
}catch{
  $record=@{timestamp=(Get-Date).ToUniversalTime().ToString('o');status='failure';error=$_.Exception.Message}
  ($record|ConvertTo-Json -Compress)|Add-Content -LiteralPath $statusLog -Encoding UTF8
  ($record|ConvertTo-Json -Compress)|Add-Content -LiteralPath $alertLog -Encoding UTF8
  try{Write-EventLog -LogName Application -Source 'MyBookingBackup' -EntryType Error -EventId 7622 -Message $_.Exception.Message}catch{}
  throw
}
