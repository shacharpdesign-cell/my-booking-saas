#!/usr/bin/env bash
set -euo pipefail

fail() { echo "PREFLIGHT_FAIL: $*" >&2; exit 1; }

command -v node >/dev/null || fail "node is missing"
command -v npm >/dev/null || fail "npm is missing"
command -v npx >/dev/null || fail "npx is missing"
command -v docker >/dev/null || fail "docker CLI is missing"
command -v psql >/dev/null || fail "psql is missing"
[ -x node_modules/.bin/playwright ] || fail "run npm ci before Playwright preflight"

node --version
npm --version
npx --no-install playwright --version

if docker info >/dev/null 2>&1; then
  echo "PASS: Docker daemon available"
else
  echo "BLOCKED: Docker daemon unavailable in this environment"
fi

echo "PASS: cloud preflight tooling"
