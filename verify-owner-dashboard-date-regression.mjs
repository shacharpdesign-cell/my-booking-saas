import fs from 'node:fs';
import { chromium } from '@playwright/test';

function credentials(path) {
  return Object.fromEntries(fs.readFileSync(path, 'utf8').trim().split(/\r?\n/).map(line => {
    const index = line.indexOf('=');
    return [line.slice(0, index), line.slice(index + 1)];
  }));
}

const browser = await chromium.launch({ headless: true });
const results = [];
for (const [label, credentialPath] of [
  ['BARBER', 'C:\\secure-release\\isolated-smart-fill-owner.txt'],
  ['BEAUTY', 'C:\\secure-release\\isolated-beauty-browser-owner.txt'],
]) {
  const values = credentials(credentialPath);
  const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const page = await context.newPage();
  const exceptions = [];
  page.on('pageerror', error => exceptions.push(error.message));
  await page.goto('http://127.0.0.1:3188/', { waitUntil: 'networkidle' });
  await page.getByLabel('כתובת אימייל').fill(values.Email);
  await page.getByLabel('סיסמה').fill(values.Password);
  await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  await page.waitForURL(/\/panel$/, { timeout: 15000 });
  await page.waitForTimeout(1200);
  await page.getByRole('button', { name: 'יומן', exact: true }).click().catch(() => {});
  await page.waitForTimeout(700);
  await page.getByRole('button', { name: 'התראות', exact: true }).click().catch(() => {});
  await page.waitForTimeout(700);
  if (label === 'BEAUTY') {
    const firstNotification = page.locator('article button').first();
    if (await firstNotification.count()) await firstNotification.click();
  }
  await page.waitForTimeout(700);
  await page.getByRole('button', { name: 'יומן', exact: true }).click().catch(() => {});
  await page.waitForTimeout(700);
  await page.screenshot({ path: `test-results/owner-dashboard-${label.toLowerCase()}-date-regression.png`, fullPage: true });
  results.push({ label, url: page.url(), exceptions, bodyHasInvalidTime: (await page.locator('body').innerText()).includes('Invalid time value') });
  await context.close();
}
console.log(JSON.stringify(results, null, 2));
await browser.close();
