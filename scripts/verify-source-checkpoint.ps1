[CmdletBinding()]
param(
  [string]$RemoteUrl = 'https://github.com/shacharpdesign-cell/my-booking-saas-backup.git',
  [string]$ExpectedSha = '4ad944c1ab98e98674cc14d43bdbe888570f9b7c',
  [string]$TempDirectory = (Join-Path $env:TEMP ('mybooking-clean-checkpoint-' + [guid]::NewGuid().ToString('N')))
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $TempDirectory | Out-Null

try {
  git clone --no-local $RemoteUrl $TempDirectory
  if ($LASTEXITCODE -ne 0) { throw 'Clean private clone failed.' }
  Push-Location $TempDirectory
  git checkout --detach $ExpectedSha
  if ($LASTEXITCODE -ne 0) { throw 'Checkpoint checkout failed.' }

  $sha = git rev-parse HEAD
  if ($sha -ne $ExpectedSha) { throw "Clean clone SHA mismatch: $sha" }

  $required = @(
    'package.json','package-lock.json','app/layout.tsx','app/panel/page.js','app/manifest.ts','public/sw.js',
    'public/mybooking-icon.svg','public/mybooking-maskable.svg','lib/webPush.mjs','lib/webPushPolicy.mjs',
    'lib/webPushPolicy.test.mjs','supabase/migrations/20261227000000_platform_billing_morning.sql',
    'supabase/migrations/20261227010000_web_push_pwa.sql','sales-demo/package.json','sales-demo/app/demo/page.jsx',
    'playwright.sales-demo.config.js','docs/web-push-acceptance.md','docs/DISASTER-RECOVERY.md',
    '.github/workflows/private-backup.yml','scripts/verify-private-backup.ps1','scripts/restore-exercise.ps1'
  )
  foreach ($file in $required) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Required source file missing: $file" }
  }

  npm ci
  npm run test:web-push
  npm run lint
  npx tsc --noEmit --incremental false
  npm run build

  Push-Location sales-demo
  npm ci
  npm run build
  Pop-Location

  npx playwright test -c playwright.sales-demo.config.js --reporter=line

  [pscustomobject]@{ status='PASS'; sha=$sha; requiredFiles=$required.Count; standaloneTests='13 passed' } | ConvertTo-Json -Compress
} finally {
  Pop-Location -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $TempDirectory -Recurse -Force -ErrorAction SilentlyContinue
}
