[CmdletBinding()]
param(
  [string]$BranchPrefix = 'checkpoint/release',
  [string]$CommitMessage = 'checkpoint: versioned MyBooking release'
)

$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\verify-private-backup.ps1"

$dirty = git status --porcelain
if (-not $dirty) { throw 'No source changes found to checkpoint.' }

$date = Get-Date -Format 'yyyyMMdd-HHmmss'
$branch = "$BranchPrefix-$date"
git switch -c $branch
if ($LASTEXITCODE -ne 0) { throw 'Unable to create release checkpoint branch.' }

$paths = @(
  'app','lib','public','supabase','docs','sales-demo','e2e','.phase2-test','scripts','.github',
  'package.json','package-lock.json','playwright*.js','next.config.ts','proxy.js','tsconfig.json','eslint.config.mjs','postcss.config.mjs','next-env.d.ts','README.md'
)
git add -A -- $paths
if ($LASTEXITCODE -ne 0) { throw 'Checkpoint staging failed.' }

$staged = git diff --cached --name-only
$forbidden = @(
  '(?:^|/)(?:\.env(?:\.local|\.staging|\.development)?$)',
  '(?:^|/)(?:node_modules|\.next|test-results|test-results-api|\.checkpoints|\.redesign-snapshot)',
  '\.(?:zip|p12|pfx|pem|key|pfx|jks)$',
  '\.(?:log)$'
)
foreach ($file in $staged) {
  foreach ($pattern in $forbidden) {
    if ($file -match $pattern) { throw "FAIL_CLOSED: forbidden checkpoint path: $file" }
  }
}

$secretPatterns = @('SUPABASE_SERVICE_ROLE_KEY=.','BOOKING_DATABASE_URL=postgres','VAPID_PRIVATE_KEY=.','NOTIFICATION_SCHEDULER_SECRET=.')
foreach ($file in $staged) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
  $text = Get-Content -LiteralPath $file -Raw -ErrorAction SilentlyContinue
  foreach ($pattern in $secretPatterns) {
    if ($text -match $pattern) { throw "FAIL_CLOSED: credential-like value in $file" }
  }
}

if (-not (git diff --cached --quiet)) {
  git diff --cached --check
  git commit -m $CommitMessage
}

$sha = git rev-parse HEAD
git push private-backup "HEAD:refs/heads/$branch"
if ($LASTEXITCODE -ne 0) { throw 'Private backup push failed.' }

$remoteSha = (git ls-remote private-backup "refs/heads/$branch" -split '\s+')[0]
if ($remoteSha -ne $sha) { throw 'FAIL_CLOSED: pushed commit SHA does not match remote SHA.' }

[pscustomobject]@{ status='PASS'; branch=$branch; sha=$sha; remoteSha=$remoteSha } | ConvertTo-Json -Compress
