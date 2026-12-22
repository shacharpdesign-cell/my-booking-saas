[CmdletBinding()]
param([string]$OutputPath=(Join-Path $PSScriptRoot '..\build\staging-release-readiness'))

$ErrorActionPreference='Stop'
$output=[IO.Path]::GetFullPath($OutputPath)
if(Test-Path -LiteralPath $output){throw 'Output path already exists; choose a new empty release package directory.'}
New-Item -ItemType Directory -Force -Path $output|Out-Null

$migrationDirectory=Join-Path $PSScriptRoot '..\supabase\migrations'
$files=@(
'20261215000000_full_product_foundations.sql','20261215000001_multi_working_intervals.sql','20261216000000_beauty_group_fitness_types.sql','20261218000000_professional_group_fitness.sql','20261219000000_booking_growth_engine.sql','20261221000000_smart_growth_actions.sql','20261222000000_notifications_automation.sql','20261223000000_wellness_business_type.sql','20261225000000_whatsapp_cloud_infrastructure.sql','20261226000000_waitlist_offers_readiness.sql','20261226010000_notification_operational_status.sql','20261226020000_waitlist_booking_api_grant.sql','20261226030000_owner_waitlist_offer_consent.sql','20261226040000_owner_onboarding_starter_services.sql','20261227000000_platform_billing_morning.sql','20261227010000_web_push_pwa.sql','20261228000000_customer_web_push.sql'
)
$releaseMigrations=Join-Path $output 'supabase\migrations'
New-Item -ItemType Directory -Force -Path $releaseMigrations|Out-Null
foreach($file in $files){Copy-Item -LiteralPath (Join-Path $migrationDirectory $file) -Destination (Join-Path $releaseMigrations $file)}

$manifest=[ordered]@{
  environment='staging'
  projectRef='xcydfltaqgqlfwmhdssd'
  projectIdentityConfirmed=$true
  projectIdentityControlPlaneVerified=$false
  hostedWritesPerformed=$false
  externalDeliveryEnabled=$false
  pilotWritesEnabled=$false
  appliedMigrations=@('20261215000000','20261215000001','20261216000000')
  pendingMigrations=@($files|ForEach-Object{$_.Substring(0,14)}|Where-Object{$_-notin @('20261215000000','20261215000001','20261216000000')})
  files=@($files|ForEach-Object{[ordered]@{file=$_;sha256=(Get-FileHash -LiteralPath (Join-Path $releaseMigrations $_)-Algorithm SHA256).Hash}})
}
$manifest|ConvertTo-Json -Depth 7|Set-Content -LiteralPath (Join-Path $output 'release-manifest.json') -Encoding UTF8

[pscustomobject]@{status='PASS';output=$output;deployable=$false}|ConvertTo-Json -Compress
