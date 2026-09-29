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

$content = $content.Replace($sourceProfileId, 'a2000000-0000-4000-8000-000000000003')
$content = $content.Replace($sourceAppointmentA, 'f2a10000-0000-4000-8000-000000000001')
$content = $content.Replace($sourceAppointmentB, 'f2a10000-0000-4000-8000-000000000002')

if ($content.Contains($sourceProfileId) -or
    $content.Contains($sourceAppointmentA) -or
    $content.Contains($sourceAppointmentB)) {
  throw 'A source evidence UUID remained in the test-only transformed migration.'
}

$directory = Split-Path -Parent $OutputPath
New-Item -ItemType Directory -Force -Path $directory | Out-Null
[IO.File]::WriteAllText($OutputPath, $content, [Text.UTF8Encoding]::new($false))
Write-Output 'Created test-only transformed migration with synthetic UUID bindings.'