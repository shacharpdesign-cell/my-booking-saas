param(
  [Parameter(Mandatory = $true)][string]$SourcePath,
  [Parameter(Mandatory = $true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$content = Get-Content -LiteralPath $SourcePath -Raw

function Get-UniqueCapture([string]$Text, [string]$Pattern, [string]$Label) {
  $matches = [regex]::Matches($Text, $Pattern)
  if ($matches.Count -ne 1) {
    throw "Expected exactly one $Label binding in Phase 2A source; found $($matches.Count)."
  }
  return $matches[0].Groups['id'].Value
}

$sourceProfileId = Get-UniqueCapture $content "VALUES\s*\(true,\s*'(?<id>[0-9a-fA-F-]{36})'::uuid\)" 'profile remediation'
$sourceAppointmentA = Get-UniqueCapture $content "\('Appointment A',\s*'(?<id>[0-9a-fA-F-]{36})'::uuid" 'Appointment A'
$sourceAppointmentB = Get-UniqueCapture $content "\('Appointment B',\s*'(?<id>[0-9a-fA-F-]{36})'::uuid" 'Appointment B'

$evidencePattern = '(?s)(INSERT INTO pg_temp\.phase2a_history_evidence\s*\(.*?\)\s*VALUES\s*)(.*?true\)\s*;)'
$evidenceMatches = [regex]::Matches($content, $evidencePattern)
if ($evidenceMatches.Count -ne 1) {
  throw "Expected exactly one Phase 2A history evidence block; found $($evidenceMatches.Count)."
}
$sourceEvidenceValues = $evidenceMatches[0].Groups[2].Value
$syntheticEvidenceValues = @'
  ('Synthetic appointment A', 'f2a10000-0000-4000-8000-000000000001'::uuid, 'noshow', 30,
   TIMESTAMPTZ '2036-10-02 09:00:00+00', TIMESTAMPTZ '2036-10-02 09:30:00+00',
   TIMESTAMP '2036-10-02 09:00:00', TIMESTAMP '2036-10-02 09:30:00',
   'synthetic phase2a fixture only', true),
  ('Synthetic appointment B', 'f2a10000-0000-4000-8000-000000000002'::uuid, 'scheduled', 30,
   TIMESTAMPTZ '2036-10-02 09:30:00+00', TIMESTAMPTZ '2036-10-02 10:00:00+00',
   TIMESTAMP '2036-10-02 09:30:00', TIMESTAMP '2036-10-02 10:00:00',
   'synthetic phase2a fixture only', true)
'@
$evidenceMatch = $evidenceMatches[0]
$content = $content.Substring(0, $evidenceMatch.Index) +
  $evidenceMatch.Groups[1].Value + $syntheticEvidenceValues.TrimEnd() + ';' +
  $content.Substring($evidenceMatch.Index + $evidenceMatch.Length)

$content = $content.Replace($sourceProfileId, 'a2000000-0000-4000-8000-000000000003')
$content = $content.Replace($sourceAppointmentA, 'f2a10000-0000-4000-8000-000000000001')
$content = $content.Replace($sourceAppointmentB, 'f2a10000-0000-4000-8000-000000000002')
$content = $content.Replace('Appointment A', 'Synthetic appointment A')
$content = $content.Replace('Appointment B', 'Synthetic appointment B')
$content = [regex]::Replace(
  $content,
  '(?m)^-- Human-confirmed evidence applies ONLY.*(?:\r?\n--.*){6}',
  '-- Synthetic local fixture evidence only; no production bindings or history are copied.'
)
$content = [regex]::Replace(
  $content,
  '(?m)^-- Verified bindings, not executed\..*(?:\r?\n--.*){2}',
  '-- Synthetic fixture bindings for disposable local validation only.'
)
$content = [regex]::Replace(
  $content,
  '(?m)^-- Historical checks above consumed A''s original noshow identity\..*\r?\n-- expected_status to no_show or normalize before those checks/corrections\.',
  '-- Validate the synthetic fixture status before applying its test normalization.'
)

if ($content.Contains($sourceProfileId) -or
    $content.Contains($sourceAppointmentA) -or
    $content.Contains($sourceAppointmentB)) {
  throw 'A source evidence UUID remained in the test-only transformed migration.'
}
if ($content.Contains($sourceEvidenceValues.Trim()) -or
    $content -match 'Human-confirmed evidence applies ONLY|Verified bindings, not executed') {
  throw 'Production-specific Phase 2A history evidence remained in the test-only transformed migration.'
}
$transformedEvidenceMatch = [regex]::Match($content, $evidencePattern)
if (-not $transformedEvidenceMatch.Success) {
  throw 'Synthetic Phase 2A history evidence block was not created.'
}
$sourceTimes = [regex]::Matches($sourceEvidenceValues, "(?:TIMESTAMPTZ|TIMESTAMP)\s+'(?<value>[^']+)'")
foreach ($sourceTime in $sourceTimes) {
  if ($transformedEvidenceMatch.Groups[2].Value.Contains($sourceTime.Groups['value'].Value)) {
    throw 'A source history timestamp remained in the test-only transformed migration.'
  }
}
$sourceReferences = [regex]::Matches($sourceEvidenceValues, ",\s*'(?<value>[^']+)'\s*,\s*true")
foreach ($sourceReference in $sourceReferences) {
  if ($transformedEvidenceMatch.Groups[2].Value.Contains($sourceReference.Groups['value'].Value)) {
    throw 'A source evidence reference remained in the test-only transformed migration.'
  }
}

$directory = Split-Path -Parent $OutputPath
New-Item -ItemType Directory -Force -Path $directory | Out-Null
[IO.File]::WriteAllText($OutputPath, $content, [Text.UTF8Encoding]::new($false))
Write-Output 'Created test-only transformed migration with synthetic UUID, status, timestamp, and evidence bindings.'