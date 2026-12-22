param(
  [Parameter(Mandatory = $true)][string]$EvidenceCsv,
  [string]$ExpectedDatabase,
  [string]$ExpectedProjectRef,
  [string]$ApprovalReference
)

$ErrorActionPreference = 'Stop'
$csvPath = (Resolve-Path -LiteralPath $EvidenceCsv).Path
$rows = @(Import-Csv -LiteralPath $csvPath)
if ($rows.Count -eq 0) { throw 'SQL Editor evidence CSV is empty.' }
$requiredHeaders = @('section','object_name','evidence_state','details')
foreach ($header in $requiredHeaders) {
  if (-not (($rows[0].PSObject.Properties.Name) -contains $header)) {
    throw "SQL Editor evidence is missing required header: $header"
  }
}

$targetRows = @($rows | Where-Object { $_.section -ceq 'target' })
if ($targetRows.Count -ne 1) { throw "Expected exactly one target row; found $($targetRows.Count)." }
try { $target = $targetRows[0].details | ConvertFrom-Json -ErrorAction Stop }
catch { throw 'The target details field is not valid JSON.' }
foreach ($property in @('database','current_role','session_role','server_version','current_user_is_superuser')) {
  if ($null -eq $target.PSObject.Properties[$property]) { throw "Target JSON is missing $property." }
}
if ($target.current_user_is_superuser -eq $true) {
  Write-Output 'WARNING privileged SQL Editor role: catalog evidence is valid, but limited-role permissions are not proven.'
  Write-Output 'BLOCKED least-privilege role proof: privileged execution may reflect superuser visibility.'
} elseif ($target.current_user_is_superuser -eq $false) {
  Write-Output 'INFO non-superuser SQL Editor role observed; effective write/catalog capabilities require the identity preflight output.'
} else {
  throw 'Target evidence does not contain a valid current_user_is_superuser boolean.'
}
if ($ExpectedDatabase -and $target.database -cne $ExpectedDatabase) { throw 'Database identity differs from the approved target.' }

$historyRows = @($rows | Where-Object { $_.section -ceq 'migration_history' })
if ($historyRows.Count -ne 1) { throw 'Evidence must contain exactly one migration_history row.' }
if ($historyRows[0].evidence_state -ceq 'RELATION_AND_VERSION_COLUMN_PRESENT') {
  Write-Output 'INFO migration ledger relation and version column are visible; exact rows were not collected by SQL Editor inventory.'
} elseif ($historyRows[0].evidence_state -in @('RELATION_ABSENT','VERSION_COLUMN_ABSENT')) {
  Write-Output 'BLOCKED migration ledger visibility is incomplete or absent.'
} else {
  throw 'Migration history evidence state is not recognized.'
}

$requiredFingerprints = @(
  '20260930193000_business_customer_information',
  '20260930220000_public_booking_policy',
  '20261029120000_business_type',
  '20261029160000_platform_admin_mvp',
  '20261030110000_trainer_sessions_mvp',
  '20261030140000_trainer_series_listing'
)
$fingerprints = @($rows | Where-Object { $_.section -ceq 'migration_fingerprint' })
if ($fingerprints.Count -ne $requiredFingerprints.Count) { throw "Expected $($requiredFingerprints.Count) migration fingerprints; found $($fingerprints.Count)." }
foreach ($name in $requiredFingerprints) {
  $matches = @($fingerprints | Where-Object { $_.object_name -ceq $name })
  if ($matches.Count -ne 1) { throw "Missing or duplicated fingerprint: $name" }
  if ($matches[0].evidence_state -ceq 'PARTIAL_FINGERPRINT') {
    Write-Output "UNKNOWN $($name): partial fingerprint"
  } elseif ($matches[0].evidence_state -ceq 'NO_FINGERPRINT_MARKERS_PRESENT') {
    Write-Output "ABSENT $($name): no fingerprint markers present"
  } elseif ($matches[0].evidence_state -ceq 'ALL_FINGERPRINT_MARKERS_PRESENT') {
    Write-Output "COMPLETE $($name): all fingerprint markers present"
  } else {
    throw "Unrecognized fingerprint state for $($name): $($matches[0].evidence_state)"
  }
}

foreach ($requiredSection in @('relation','column','constraint','index','rls_policy','function','trigger','object_grant','role')) {
  if (-not @($rows | Where-Object { $_.section -ceq $requiredSection }).Count) {
    throw "Required evidence section is missing or empty: $requiredSection"
  }
}

$requiredNineSections = @(
  'Phase 2A foundation','Phase 2B booking','Barber booking','Customer information',
  'Public booking policy','Business Type','Admin','Trainer MVP','Trainer series listing'
)
$nineSections = @($rows | Where-Object { $_.section -ceq 'nine_section_evidence' })
if ($nineSections.Count -ne $requiredNineSections.Count) { throw "Expected exactly nine explicit feature-area rows; found $($nineSections.Count)." }
foreach ($feature in $requiredNineSections) {
  $matches = @($nineSections | Where-Object { $_.object_name -ceq $feature })
  if ($matches.Count -ne 1) { throw "Missing or duplicated nine-section evidence: $feature" }
  if ($matches[0].evidence_state -ceq 'ALL_REQUIRED_MARKERS_PRESENT') {
    Write-Output "COMPLETE $($feature): catalog markers present"
  } elseif ($matches[0].evidence_state -ceq 'INCOMPLETE_FINGERPRINT') {
    Write-Output "UNKNOWN $($feature): incomplete catalog fingerprint"
  } else {
    throw "Contradictory or malformed nine-section evidence for $($feature): $($matches[0].evidence_state)"
  }
}

$definitionRows = @($rows | Where-Object { $_.section -in @('function','trigger','view_definition','constraint') })
if (@($definitionRows | Where-Object { $_.object_name -match '(?i)(password|secret|api[_-]?key|private[_-]?key)' }).Count -gt 0) {
  throw 'Object names appear credential-bearing; evidence requires independent review and redaction.'
}

Write-Output "PASS evidence structure: $($rows.Count) rows"
Write-Output "PASS target: $($target.database) / $($target.current_role) / PostgreSQL $($target.server_version)"
Write-Output 'PASS no application-table or migration-history rows are collected by this inventory'
if ($ApprovalReference) { Write-Output 'INFO approval reference supplied outside CSV validation' }
if ($ExpectedProjectRef) { Write-Output 'INFO project ref requires separate control-plane identity verification' }
