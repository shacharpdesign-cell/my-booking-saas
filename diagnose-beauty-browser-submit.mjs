import { chromium } from '@playwright/test';

const browser = await chromium.launch({ headless: true });
const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
const page = await context.newPage();
const capture = [];
page.on('response', async response => {
  if (response.url().includes('/api/bookings')) {
    let body = '';
    try { body = await response.text(); } catch {}
    capture.push({ url: response.url(), status: response.status(), body });
  }
});
page.on('console', message => {
  if (message.type() === 'error') capture.push({ consoleError: message.text() });
});
await page.goto('http://127.0.0.1:3188/beauty-browser-my1uwoxf', { waitUntil: 'networkidle' });
await page.getByRole('button').filter({ hasText: 'טיפול פנים לגמרי' }).first().click();
await page.getByLabel('תאריך').fill('2026-12-28');
await page.getByRole('button', { name: '09:00', exact: true }).waitFor({ state: 'visible', timeout: 30000 });
await page.getByRole('button', { name: '09:00', exact: true }).click();
await page.getByLabel('שם מלא').fill('BEAUTY UI GENUINE 20261228 0900');
await page.getByLabel('טלפון נייד').fill('0500000000');
await page.getByRole('button', { name: 'קביעת תור', exact: true }).click();
await page.waitForTimeout(2500);
await page.screenshot({ path: 'test-results/beauty-ui-submit-diagnostic.png', fullPage: true });
console.log(JSON.stringify({ capture, confirmationCount: await page.getByText('התור נקבע בהצלחה', { exact: true }).count(), body: (await page.locator('body').innerText()).slice(0, 1800) }, null, 2));
await browser.close();
