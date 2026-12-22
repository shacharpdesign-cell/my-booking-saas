import { defineConfig } from '@playwright/test';

const baseURL = 'http://127.0.0.1:3192';

export default defineConfig({
  testDir: './e2e',
  testMatch: ['**/sales-demo.spec.js', '**/wellness-sales.spec.js'],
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
  },
  webServer: {
    command: 'npm run build && npm run start -- --hostname 127.0.0.1 --port 3192',
    cwd: './sales-demo',
    url: baseURL,
    timeout: 120_000,
    reuseExistingServer: false,
  },
});
