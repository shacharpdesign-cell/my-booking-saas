import fs from 'node:fs';
import { chromium } from '@playwright/test';

function credentials(path) {
  return Object.fromEntries(fs.readFileSync(path, 'utf8').trim().split(/\r?\n/).map(line => {
    const index = line.indexOf('=');
    return [line.slice(0, index), line.slice(index + 1)];
  }));
}

const browser = await chromium.launch({ headless: true });
const accounts = [
  ['BARBER', 'C:\\secure-release\\isolated-smart-fill-owner.txt'],
  ['BEAUTY', 'C:\\secure-release\\isolated-beauty-sprint-20261224-owner.txt'],
];
const results = [];
for (const [label, path] of accounts) {
  const values = credentials(path);
  const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const page = await context.newPage();
  const exceptions = [];
  page.on('pageerror', error => exceptions.push(error.message));
  await page.goto('http://127.0.0.1:3188/', { waitUntil: 'networkidle' });
  await page.getByLabel('כתובת אימייל').fill(values.Email);
  await page.getByLabel('סיסמה').fill(values.Password);
  await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  await page.waitForURL(/\/panel$/, { timeout: 15000 });
  await page.waitForTimeout(1000);
  await page.evaluate(() => {
    const button = [...document.querySelectorAll('button')].find(item => item.innerText.trim() === 'עוד');
    button?.click();
  });
  await page.waitForTimeout(300);
  await page.evaluate(() => {
    const button = [...document.querySelectorAll('button')].find(item => item.innerText.includes('Smart Fill'));
    button?.click();
  });
  await page.waitForTimeout(3000);
  if (label === 'BEAUTY') {
    await page.evaluate(() => {
      const button = [...document.querySelectorAll('button')].find(item => item.innerText.trim() === 'מותאם');
      button?.click();
    });
    await page.waitForTimeout(500);
    await page.getByLabel('מתאריך').fill('2028-03-10').catch(() => {});
    await page.getByLabel('עד תאריך').fill('2028-03-10').catch(() => {});
    await page.waitForTimeout(500);
    await page.evaluate(() => {
      const button = [...document.querySelectorAll('button')].find(item => item.innerText.includes('זיהוי הזדמנויות'));
      button?.click();
    });
    await page.waitForTimeout(2500);
  }
  await page.screenshot({ path: `test-results/smart-fill-mobile-${label.toLowerCase()}-after.png`, fullPage: true });
  const body = await page.locator('body').innerText();
  results.push({
    label,
    exceptions,
    hasCanonicalLabels: body.includes('מקום שהתפנה') || body.includes('ביקוש לקוח שלא מולא'),
    hasCancelledActions: body.includes('מילוי אוטומטי') && body.includes('מילוי ידני') && body.includes('השאר פנוי להזמנה') && body.includes('נעילת השעה'),
    hasUnmetActions: body.includes('שליחת הצעה') || body.includes('בחירת זמן אחר') || body.includes('השאר ברשימת המתנה'),
    hasRedundantScores: /ציון התאמה|no-show|preferred_weekday_score/.test(body),
    bodyExcerpt: body.slice(body.indexOf('הזדמנויות') >= 0 ? body.indexOf('הזדמנויות') : 0, body.indexOf('הזדמנויות') >= 0 ? body.indexOf('הזדמנויות') + 2600 : 2600),
  });
  await context.close();
}
console.log(JSON.stringify(results, null, 2));
await browser.close();
