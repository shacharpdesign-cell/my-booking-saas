param(
  [string]$EvidenceCsv,
  [string]$BaselineSql,
  [switch]$SyntheticFixture
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

$expected = @(
  [pscustomobject]@{Version='20261029110000'; File='20261029110000_public_booking_policy_catalog_correction.sql'; Hash='42031577cb62c2c92e3046dbdc405c966697e2b7d809efe8dc943d497c8a5bca'},
  [pscustomobject]@{Version='20261029120000'; File='20261029120000_business_type.sql'; Hash='43e0b171a96ce59d5667f8cfbb57484e5b9737ed1b27117776c547bdc8d6aa87'},
  [pscustomobject]@{Version='20261029130000'; File='20261029130000_current_auth_uid_wrapper.sql'; Hash='c1f00c3d8b894a445bf89b94e367ae1573bc97590f887cee7c422819d7c20427'},
  [pscustomobject]@{Version='20261029160000'; File='20261029160000_platform_admin_mvp.sql'; Hash='b9d71056df8c231e4d212b3751b2acdf36ab6bf223ed9c7343f5a0ae28fd231d'},
  [pscustomobject]@{Version='20261030110000'; File='20261030110000_trainer_sessions_mvp.sql'; Hash='60057c5e0be1c9f7cf3226c9bf40667cdfb13d6182b0ee97949ea22112d7c6ce'},
  [pscustomobject]@{Version='20261030140000'; File='20261030140000_trainer_series_listing.sql'; Hash='b952e8fd113e59d66a3c25f7827d983c4dfab9958f54fa5600a1ce044c1953f8'}
)

foreach ($migration in $expected) {
  $path = Join-Path $repoRoot "supabase\migrations\$($migration.File)"
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing forward migration: $($migration.File)" }
  $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -cne $migration.Hash) { throw "Migration hash mismatch: $($migration.File)" }
}
Write-Output 'PASS forward migration order and pinned hashes: six migrations'

if ($EvidenceCsv) {
  $csvPath = (Resolve-Path -LiteralPath $EvidenceCsv).Path
  $rows = @(Import-Csv -LiteralPath $csvPath)
  if ($rows.Count -eq 0) { throw 'Evidence CSV is empty.' }
  foreach ($header in @('section','object_name','evidence_state','details')) {
    if (-not (($rows[0].PSObject.Properties.Name) -contains $header)) { throw "Evidence CSV missing header: $header" }
  }
  $targetRows = @($rows | Where-Object { $_.section -ceq 'target' })
  if ($targetRows.Count -ne 1) { throw "Expected exactly one target row; found $($targetRows.Count)." }
  try { $target = $targetRows[0].details | ConvertFrom-Json -ErrorAction Stop }
  catch { throw 'Target details field is not valid JSON.' }
  foreach ($property in @('database','current_role','session_role','server_version','server_version_num','current_user_is_superuser','bypasses_rls')) {
    if ($null -eq $target.PSObject.Properties[$property]) { throw "Target JSON missing property: $property" }
  }
  if ($target.current_user_is_superuser -eq $true) {
    Write-Output 'WARNING privileged catalog evidence; limited-role permissions remain unproven.'
  }

  $finalSections = @($rows | Where-Object { $_.section -ceq 'object_dependency' })
  if ($finalSections.Count -gt 0) {
    foreach ($section in @('target','role','role_membership','object_dependency','public_booking_preflight','source_column','extension','migration_history_catalog')) {
      $count = @($rows | Where-Object { $_.section -ceq $section }).Count
      if ($count -eq 0) { throw "Missing required final collector section: $section" }
    }
  } else {
    foreach ($section in @('role','role_membership','relation','column','constraint','index','rls_policy','function','acl_relation','acl_function','extension','migration_history_catalog')) {
      $count = @($rows | Where-Object { $_.section -ceq $section }).Count
      if ($count -eq 0) { throw "Missing required legacy evidence section: $section" }
    }
  }

  if ($finalSections.Count -gt 0) {
    foreach ($requiredRole in @('postgres','supabase_admin','anon','authenticated','service_role','booking_api','booking_executor')) {
      $roleRows = @($rows | Where-Object { $_.section -ceq 'role' -and $_.object_name -ceq $requiredRole })
      if ($roleRows.Count -ne 1) { throw "Missing or duplicated required role: $requiredRole" }
      if ($roleRows[0].evidence_state -ceq 'ABSENT') { throw "Required role is absent: $requiredRole" }
    }
    foreach ($requiredExtension in @('btree_gist','pgcrypto','uuid-ossp')) {
      $extensionRows = @($rows | Where-Object { $_.section -ceq 'extension' -and $_.object_name -ceq $requiredExtension })
      if ($extensionRows.Count -ne 1) { throw "Missing or duplicated required extension: $requiredExtension" }
      if ($extensionRows[0].evidence_state -ceq 'ABSENT') { throw "Required extension is absent: $requiredExtension" }
    }
  }
  if ($SyntheticFixture) {
    Write-Output 'INFO evidence marked synthetic; never interpret as Production compatibility.'
  } else {
    if ($target.database -match '(synthetic|fixture|localhost|postgres)$') { throw 'Evidence resembles local synthetic output but SyntheticFixture was not declared.' }
  }
  Write-Output "PASS evidence structure: $($rows.Count) rows"
}

if ($BaselineSql) {
  $baselinePath = (Resolve-Path -LiteralPath $BaselineSql).Path
  $text = Get-Content -LiteralPath $baselinePath -Raw
  foreach ($forbidden in @('COPY ','INSERT INTO ','COPY\s+','\bCREATE DATABASE\b','\bALTER DATABASE\b','\bsupabase_migrations\.schema_migrations\b')) {
    if ($text -match ('(?im)' + $forbidden)) { throw "Baseline SQL is not schema-only-safe: matched $forbidden" }
  }
  foreach ($required in @('CREATE TABLE','CREATE FUNCTION','ALTER TABLE')) {
    if ($text -notmatch ('(?im)' + [regex]::Escape($required))) { throw "Baseline SQL missing required schema category: $required" }
  }
  if ($SyntheticFixture) {
    Write-Output 'PASS synthetic baseline shape validated; not Production compatibility'
  } else {
    Write-Output 'PASS schema-only baseline safety structure validated'
  }
}

Write-Output 'BLOCKED canonical baseline restore: no genuine schema-only artifact was accessed'
Write-Output 'BLOCKED hosted compatibility: no hosted connection or migration execution performed'
