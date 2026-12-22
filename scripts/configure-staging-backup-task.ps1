[CmdletBinding()]
param(
  [string]$TaskName = 'MyBooking Staging Independent Backup',
  [string]$DailyTime = '02:30'
)

$ErrorActionPreference = 'Stop'
$repoRoot=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$backupScript=Join-Path $repoRoot 'scripts\backup-staging.ps1'
$storageScript=Join-Path $repoRoot 'scripts\backup-staging-storage.ps1'
if(-not (Test-Path -LiteralPath $backupScript -PathType Leaf)){throw 'Database backup script missing.'}

$command="powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$backupScript`" -AllowPublicNetwork; if (`$LASTEXITCODE -ne 0) { exit `$LASTEXITCODE }; powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$storageScript`" -AllowPublicNetwork"
$action=New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -Command `"$command`""
$trigger=New-ScheduledTaskTrigger -Daily -At $DailyTime
$settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances 'IgnoreNew' -ExecutionTimeLimit ([TimeSpan]::FromHours(6))
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -User $env:USERDOMAIN\$env:USERNAME -RunLevel Limited -Description 'MyBooking Staging independent encrypted database and Storage backup.' -Force

[pscustomobject]@{status='PASS';taskName=$TaskName;dailyTime=$DailyTime;localComputerRequired=$true}|ConvertTo-Json -Compress
