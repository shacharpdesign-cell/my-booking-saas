import { defineConfig } from '@playwright/test';

const supabaseUrl = process.env.PHASE2_LOCAL_SUPABASE_URL || '';
const anonKey = process.env.PHASE2_LOCAL_SUPABASE_ANON_KEY || '';
const databaseUrl = process.env.PHASE2_LOCAL_BOOKING_DATABASE_URL || '';
const outputDir = process.env.PHASE2_LOCAL_TEST_OUTPUT_DIR || '';

if (supabaseUrl !== 'http://127.0.0.1:55421' || !anonKey || !databaseUrl || !outputDir.includes('.phase2-test')) {
  throw new Error('BARBER Smart Fill acceptance requires the isolated loopback environment.');
}

export default defineConfig({
  testDir: '../../e2e',
  testMatch: 'barber-smart-fill.acceptance.spec.js',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: 'list',
  timeout: 120000,
  expect: { timeout: 10000 },
  outputDir,
  use: { baseURL: 'http://127.0.0.1:3188' },
  webServer: {
    command: 'npm run build && npm run start -- --hostname 127.0.0.1 --port 3188',
    url: 'http://127.0.0.1:3188',
    timeout: 120000,
    reuseExistingServer: false,
  },
});
