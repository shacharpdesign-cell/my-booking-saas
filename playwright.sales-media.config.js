import { defineConfig } from '@playwright/test';

export default defineConfig({
  testDir: './e2e',
  testMatch: '**/sales-media.spec.js',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: 'list',
  timeout: 60_000,
  expect: { timeout: 10_000 },
  outputDir: 'test-results/sales-media-videos',
  webServer: {
    command: 'npm run start -- --hostname 127.0.0.1 --port 3192',
    cwd: './sales-demo',
    url: 'http://127.0.0.1:3192',
    timeout: 120_000,
    reuseExistingServer: true,
  },
  use: {
    baseURL: 'http://127.0.0.1:3192',
    browserName: 'chromium',
    headless: true,
    video: { mode: 'on', size: { width: 1280, height: 720 } },
  },
});
