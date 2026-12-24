import fs from 'node:fs';
import { chromium } from '@playwright/test';

const credentialText = fs.readFileSync('C:\\secure-release\\isolated-beauty-browser-owner.txt', 'utf8');
const credentials = Object.fromEntries(credentialText.trim().split(/\r?\n/).map(line => {
  const index = line.indexOf('=');
  return [line.slice(0, index), line.slice(index + 1)];
}));
const browser = await chromium.launch({ headless: true });
const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
const page = await context.newPage();
await page.goto('http://127.0.0.1:3188/', { waitUntil: 'networkidle' });
await page.getByLabel('כתובת אימייל').fill(credentials.Email);
await page.getByLabel('סיסמה').fill(credentials.Password);
await page.getByRole('button', { name: 'התחברות', exact: true }).click();
await page.waitForURL(/\/panel$/, { timeout: 15000 });
await page.getByRole('button', { name: 'יומן', exact: true }).click();
await page.waitForTimeout(1200);
await page.getByRole('button', { name: 'מותאם', exact: true }).click();
await page.getByLabel('מתאריך').fill('2026-12-28');
await page.getByLabel('עד תאריך').fill('2026-12-28');
await page.waitForTimeout(1200);
for (let index = 0; index < 4; index += 1) {
  await page.getByRole('button', { name: 'יום הבא', exact: true }).click();
  await page.waitForTimeout(250);
}
await page.waitForTimeout(1200);
await page.screenshot({ path: 'test-results/beauty-ui-genuine-owner-calendar.png', fullPage: true });
const body = await page.locator('body').innerText();
console.log(JSON.stringify({ url: page.url(), showsNewAppointment: body.includes('BEAUTY UI GENUINE 20261228 0900') || body.includes('09:00'), body: body.slice(0, 2200) }, null, 2));
await browser.close();
