import { defineConfig } from '@playwright/test';

const appOrigin = 'http://127.0.0.1:3188';
const databaseUrl = process.env.PHASE2_E2E_DATABASE_URL || '';
const databaseCa = process.env.PHASE2_E2E_DATABASE_CA || '';
const rateLimitSecret = process.env.PHASE2_E2E_RATE_LIMIT_SECRET || '';
const trainerSessionId = process.env.PHASE2_E2E_TRAINER_SESSION_ID || '';

const isolatedDatabaseUrl = /^postgres(?:ql)?:\/\/(?:booking_api|postgres)@(?:localhost|127\.0\.0\.1):55422\/(?:phase2b_test|postgres)\?sslmode=(?:disable|verify-full)$/.test(databaseUrl);
if (!isolatedDatabaseUrl
  || rateLimitSecret.length < 32
  || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(trainerSessionId)) {
  throw new Error('Trainer API E2E must be launched by the isolated Docker harness with a loopback-only booking_api URL and test CA.');
}

export default defineConfig({
  testDir: './e2e',
  testMatch: '**/trainer-api.integration.spec.js',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: 'list',
  timeout: 30_000,
  expect: { timeout: 8_000 },
  outputDir: 'test-results-api',
  use: { baseURL: appOrigin },
  webServer: {
    command: 'npm run dev -- --hostname 127.0.0.1 --port 3188',
    url: appOrigin,
    timeout: 120_000,
    reuseExistingServer: false,
    env: {
      NEXT_PUBLIC_SUPABASE_URL: `${appOrigin}/mock-supabase`,
      NEXT_PUBLIC_SUPABASE_ANON_KEY: 'isolated-api-e2e-anon-fixture-only',
      BOOKING_DATABASE_URL: databaseUrl,
      BOOKING_DATABASE_CA: databaseCa,
      BOOKING_RATE_LIMIT_SECRET: rateLimitSecret,
      VERCEL: '1',
      PHASE2_E2E_TRAINER_SESSION_ID: trainerSessionId,
      SUPABASE_SERVICE_ROLE_KEY: '',
      PILOT_MAINTENANCE_MODE: 'false',
    },
  },
});
