import { defineConfig } from '@playwright/test';

const baseURL = 'http://127.0.0.1:3191';

export default defineConfig({
  testDir: './e2e',
  testIgnore: '**/trainer-api.integration.spec.js',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: 'list',
  timeout: 45_000,
  expect: { timeout: 8_000 },
  outputDir: 'test-results',
  use: {
    baseURL,
    browserName: 'chromium',
    headless: true,
    trace: 'retain-on-failure',
    launchOptions: {
      args: ['--no-proxy-server', '--disable-features=BlockInsecurePrivateNetworkRequests'],
    },
  },
  webServer: {
    command: 'npm run build && npm run start -- --hostname 127.0.0.1 --port 3191',
    url: baseURL,
    timeout: 120_000,
    reuseExistingServer: false,
    env: {
      NEXT_PUBLIC_SUPABASE_URL: `${baseURL}/mock-supabase`,
      NEXT_PUBLIC_SUPABASE_ANON_KEY: 'playwright-anon-fixture-only',
      BOOKING_DATABASE_URL: '',
      BOOKING_DATABASE_CA: '',
      SUPABASE_SERVICE_ROLE_KEY: '',
      PILOT_MAINTENANCE_MODE: 'false',
      HTTP_PROXY: '',
      HTTPS_PROXY: '',
      ALL_PROXY: '',
      NO_PROXY: '127.0.0.1,localhost',
    },
  },
});