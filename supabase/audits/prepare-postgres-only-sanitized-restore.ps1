param(
  [Parameter(Mandatory = $true)]
  [string]$SourceBaseline,
  [Parameter(Mandatory = $true)]
  [string]$OutputBaseline
)

$ErrorActionPreference = 'Stop'

$expectedSourceSha256 = '76CA2C865BD986F3055CEECC6C4E044F961272DC1F90C4D18AD17CBDB3AB2097'
$sourceFullPath = (Resolve-Path -LiteralPath $SourceBaseline).Path
$outputFullPath = [IO.Path]::GetFullPath($OutputBaseline)

if ((Get-FileHash -LiteralPath $sourceFullPath -Algorithm SHA256).Hash -cne $expectedSourceSha256) {
  throw 'Existing sanitized baseline hash mismatch; refusing to transform.'
}
if (Test-Path -LiteralPath $outputFullPath) {
  throw 'Refusing to overwrite an existing transformed baseline.'
}

$baseline = Get-Content -LiteralPath $sourceFullPath -Raw
$createSchemaBlock = "CREATE SCHEMA phase2_private;`n`n`nALTER SCHEMA phase2_private OWNER TO postgres;"
$replacementBlock = "-- postgres-only restore: phase2_private is precreated by the restore wrapper.`nALTER SCHEMA phase2_private OWNER TO postgres;"

if (-not $baseline.Contains($createSchemaBlock)) {
  throw 'Expected sanitized baseline schema block was not found; refusing broad transformation.'
}

$baseline = $baseline.Replace($createSchemaBlock, $replacementBlock)
[IO.File]::WriteAllText($outputFullPath, $baseline, [Text.UTF8Encoding]::new($false))

Write-Output ((Get-FileHash -LiteralPath $outputFullPath -Algorithm SHA256).Hash)
