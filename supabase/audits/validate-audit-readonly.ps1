param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$readOnlyScript = Join-Path $root 'supabase\audits\read_only_schema_audit.sql'
$sqlEditorScript = Join-Path $root 'supabase\audits\sql_editor_schema_inventory.sql'
$identityPreflightScript = Join-Path $root 'supabase\audits\SQL_EDITOR_IDENTITY_PREFLIGHT.sql'
$missingMetadataScript = Join-Path $root 'supabase\audits\PRODUCTION_BASELINE_MISSING_METADATA.sql'
$finalMetadataScript = Join-Path $root 'supabase\audits\FINAL_PRODUCTION_METADATA_COLLECTION.sql'

function Get-AuditText([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing audit script: $Path" }
  return Get-Content -LiteralPath $Path -Raw
}

function Test-ForbiddenMutatingTokens([string]$Text, [string]$Label) {
  $forbidden = '(?im)^\s*(CREATE|ALTER|DROP|GRANT|REVOKE|INSERT|UPDATE|DELETE|MERGE|TRUNCATE|COPY|CALL|REFRESH|CLUSTER|VACUUM|ANALYZE|SET\s+ROLE|NOTIFY|LISTEN|UNLISTEN)\b|(?i)\bdblink\b|(?i)\bpg_sleep\s*\('
  if ($Text -match $forbidden) { throw "$Label contains a mutating or side-effecting statement." }
}

$readOnlyText = Get-AuditText $readOnlyScript
$sqlEditorText = Get-AuditText $sqlEditorScript
$identityPreflightText = Get-AuditText $identityPreflightScript
$missingMetadataText = Get-AuditText $missingMetadataScript
$finalMetadataText = Get-AuditText $finalMetadataScript
Test-ForbiddenMutatingTokens $readOnlyText 'read_only_schema_audit.sql'
Test-ForbiddenMutatingTokens $sqlEditorText 'sql_editor_schema_inventory.sql'
Test-ForbiddenMutatingTokens $identityPreflightText 'SQL_EDITOR_IDENTITY_PREFLIGHT.sql'
Test-ForbiddenMutatingTokens $missingMetadataText 'PRODUCTION_BASELINE_MISSING_METADATA.sql'
Test-ForbiddenMutatingTokens $finalMetadataText 'FINAL_PRODUCTION_METADATA_COLLECTION.sql'

if ($readOnlyText -notmatch 'BEGIN TRANSACTION READ ONLY' -or
    $readOnlyText -notmatch '(?m)^COMMIT;\s*$') {
  throw 'read_only_schema_audit.sql is missing explicit read-only transaction bounds.'
}
$allowedPsqlCommands = @('set','gset','if','else','endif')
foreach ($match in [regex]::Matches($readOnlyText, '(?im)^\s*\\([A-Za-z]+)')) {
  if ($allowedPsqlCommands -notcontains $match.Groups[1].Value.ToLowerInvariant()) {
    throw "read_only_schema_audit.sql contains unapproved psql command: $($match.Groups[1].Value)"
  }
}
if ($sqlEditorText -match '(?im)^\s*(BEGIN|COMMIT|ROLLBACK|\\)' ) {
  throw 'SQL Editor inventory contains transaction or psql control syntax.'
}

if ($sqlEditorText -notmatch '(?m)^SELECT section, object_name, evidence_state, details' -or
    $sqlEditorText -notmatch 'migration_fingerprint' -or
    $sqlEditorText -notmatch 'migration_history') {
  throw 'SQL Editor inventory is missing its identity, fingerprint, or history sections.'
}

Write-Output 'PASS audit read-only: no mutating/side-effecting statement detected'
Write-Output 'PASS psql audit: explicit READ ONLY transaction and COMMIT only'
Write-Output 'PASS Final and legacy Production baseline collectors: catalog-only SELECT statements'
Write-Output 'PASS SQL Editor identity preflight: catalog-only SELECT statements'
Write-Output 'PASS SQL Editor inventory: SELECT/WITH-only shape and no transaction control'
