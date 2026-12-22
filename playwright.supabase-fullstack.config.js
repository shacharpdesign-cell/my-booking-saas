import { defineConfig } from '@playwright/test';

const appOrigin = 'http://127.0.0.1:3188';
const supabaseUrl = process.env.PHASE2_LOCAL_SUPABASE_URL || '';
const anonKey = process.env.PHASE2_LOCAL_SUPABASE_ANON_KEY || '';
const serviceRoleKey = process.env.PHASE2_LOCAL_SUPABASE_SERVICE_ROLE_KEY || '';
const databaseUrl = process.env.PHASE2_LOCAL_BOOKING_DATABASE_URL || '';
const databaseCa = process.env.PHASE2_LOCAL_BOOKING_DATABASE_CA || '';
const rateLimitSecret = process.env.PHASE2_LOCAL_RATE_LIMIT_SECRET || '';
const trainerSessionId = process.env.PHASE2_LOCAL_TRAINER_SESSION_ID || '';
const outputDir = process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR || '';

if (supabaseUrl !== 'http://127.0.0.1:55421'
  || !anonKey || !serviceRoleKey
  || !/^postgres(?:ql)?:\/\/booking_api:[0-9a-f]{64}@127\.0\.0\.1:55422\/postgres\?sslmode=verify-full$/.test(databaseUrl)
  || !databaseCa || !rateLimitSecret || !/^[0-9a-f]{64}$/.test(rateLimitSecret)
  || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(trainerSessionId)
  || !outputDir || !outputDir.includes('.phase2-test')) {
  throw new Error('Full-stack E2E requires the verified loopback-only synthetic Supabase environment.');
}

export default defineConfig({
  testDir: './e2e',
  testMatch: ['**/supabase-fullstack.integration.spec.js', '**/trainer-api.integration.spec.js'],
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: 'list',
  timeout: 60_000,
  expect: { timeout: 10_000 },
  outputDir,
  use: { baseURL: appOrigin },
  webServer: {
    command: 'npm run build && npm run start -- --hostname 127.0.0.1 --port 3188',
    url: appOrigin,
    timeout: 120_000,
    reuseExistingServer: false,
    env: {
      NEXT_PUBLIC_SUPABASE_URL: supabaseUrl,
      NEXT_PUBLIC_SUPABASE_ANON_KEY: anonKey,
      SUPABASE_SERVICE_ROLE_KEY: serviceRoleKey,
      BOOKING_DATABASE_URL: databaseUrl,
      BOOKING_DATABASE_CA: databaseCa,
      BOOKING_RATE_LIMIT_SECRET: rateLimitSecret,
      APP_BASE_URL: appOrigin,
      VERCEL: '1',
      PILOT_MAINTENANCE_MODE: 'false',
    },
  },
});
