import { chromium } from '@playwright/test';

const base = 'http://127.0.0.1:3188';
const results = [];

for (const type of ['barber', 'beauty']) {
  const stamp = `${type.slice(0, 1)}${Date.now().toString(36).slice(-6)}${Math.random().toString(36).slice(-3)}`;
  const slug = `${type}-final-${stamp}`;
  const email = `${slug}@example.test`;
  const password = `Final!${stamp}2026`;
  const browser = await chromium.launch({ headless: true });
  const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const page = await context.newPage();

  await page.goto(base, { waitUntil: 'networkidle' });
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  await page.getByRole('button', { name: type === 'barber' ? 'מספרה / ברבר' : 'יופי וקוסמטיקה', exact: true }).click();
  await page.getByLabel('שם העסק').fill(type === 'barber' ? `מספרה סופית ${stamp}` : `יופי סופית ${stamp}`);
  await page.getByLabel('טלפון העסק').fill(type === 'barber' ? '0503333333' : '0504444444');
  await page.getByLabel('כתובת', { exact: true }).fill(`רחוב האור 20 ${stamp}`);
  await page.getByLabel(/כתובת לעמוד העסק/).fill(slug);
  await page.getByLabel('אימייל').fill(email);
  await page.getByLabel('סיסמה').fill(password);

  await page.reload({ waitUntil: 'networkidle' });
  await page.getByRole('button', { name: 'פתיחת עסק חדש', exact: true }).click();
  const restored = await page.getByLabel('שם העסק').inputValue();
  await page.getByLabel('אימייל').fill(email);
  await page.getByLabel('סיסמה').fill(password);
  await page.getByRole('button', { name: 'המשך לשירותים', exact: true }).click();
  await page.getByRole('button', { name: 'המשך לעיצוב', exact: true }).click();
  await page.getByRole('button', { name: type === 'barber' ? /NOIR/ : /SOFT/ }).first().click({ force: true });
  await page.screenshot({ path: `test-results/final-${type}-mobile-step3.png`, fullPage: true });
  await page.getByRole('button', { name: 'השלמת פתיחת העסק', exact: true }).click();
  await page.waitForTimeout(3000);

  if (await page.getByText('החשבון נוצר.', { exact: false }).count()) {
    await page.locator('input[type="email"]').fill(email);
    await page.locator('input[type="password"]').fill(password);
    await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  }
  await page.waitForTimeout(5000);
  const postLoginBody = await page.locator('body').innerText();
  const completionScreen = await page.getByText('העסק שלך מוכן!', { exact: true }).count();
  const loginScreen = postLoginBody.includes('התחברות למערכת');
  const dashboardScreen = page.url().includes('/panel');

  if (completionScreen) {
    await page.getByRole('button', { name: 'כניסה ללוח הבעלים', exact: true }).click();
  }
  await page.waitForURL(/\/panel$/, { timeout: 15000 }).catch(() => {});
  await page.setViewportSize({ width: 1280, height: 900 });
  await page.waitForTimeout(1000);
  await page.screenshot({ path: `test-results/final-${type}-desktop-panel.png`, fullPage: true });

  await page.setViewportSize({ width: 390, height: 844 });
  await page.evaluate(() => {
    const buttons = [...document.querySelectorAll('button')];
    buttons.find(button => button.innerText.includes('חשבון והגדרות') || button.getAttribute('aria-label')?.includes('חשבון'))?.click();
  });
  await page.waitForTimeout(300);
  const logoutButton = page.getByRole('button', { name: 'התנתקות', exact: true });
  if (await logoutButton.count()) {
    await logoutButton.click();
    await page.waitForURL(/\/$/, { timeout: 15000 }).catch(() => {});
  }
  await page.goto(base, { waitUntil: 'networkidle' });
  await page.locator('input[type="email"]').fill(email);
  await page.locator('input[type="password"]').fill(password);
  await page.getByRole('button', { name: 'התחברות', exact: true }).click();
  await page.waitForURL(/\/panel$/, { timeout: 15000 });
  await page.waitForTimeout(1200);
  const directMobileLogin = page.url().includes('/panel');

  await page.screenshot({ path: `test-results/final-${type}-mobile-direct-login.png`, fullPage: true });

  const publicPage = await context.newPage();
  await publicPage.setViewportSize({ width: 390, height: 844 });
  await publicPage.goto(`${base}/${slug}`, { waitUntil: 'networkidle' });
  const serviceName = type === 'barber' ? 'תספורת ועיצוב' : 'ניקוי עמוק לפנים';
  await publicPage.getByRole('button').filter({ hasText: serviceName }).first().click();
  await publicPage.getByLabel('תאריך').fill('2026-12-28');
  await publicPage.waitForTimeout(1200);
  await publicPage.getByRole('button', { name: '09:00', exact: true }).click();
  await publicPage.getByLabel('שם מלא').fill(`לקוח סופי ${type}`);
  await publicPage.getByLabel('טלפון נייד').fill(type === 'barber' ? '0505555555' : '0506666666');
  await publicPage.getByRole('button', { name: 'קביעת תור', exact: true }).click();
  await publicPage.waitForTimeout(2500);
  const publicConfirmed = (await publicPage.locator('body').innerText()).includes('התור נקבע בהצלחה');
  await publicPage.getByText('קישור לניהול התור', { exact: true }).waitFor({ state: 'visible', timeout: 5000 }).catch(() => {});
  const managementLink = await publicPage.locator('a').evaluateAll(anchors => anchors.map(anchor => anchor.getAttribute('href')).find(href => href?.includes('/manage/#')) || null);

  let customerCancelled = false;
  if (managementLink) {
    await publicPage.goto(managementLink.startsWith('http') ? managementLink : `${base}${managementLink}`, { waitUntil: 'networkidle' });
    await publicPage.waitForTimeout(1000);
    const cancelButton = publicPage.getByRole('button', { name: 'ביטול התור', exact: true });
    if (await cancelButton.count()) {
      await cancelButton.click();
      await publicPage.waitForTimeout(1800);
      customerCancelled = (await publicPage.locator('body').innerText()).includes('התור בוטל');
    }
  }

  await publicPage.screenshot({ path: `test-results/final-${type}-mobile-public-cancel.png`, fullPage: true });

  results.push({ type, slug, restored: Boolean(restored), completionScreen: Boolean(completionScreen), loginScreen, dashboardScreen, directMobileLogin, publicConfirmed, customerCancelled, managementLinkCaptured: Boolean(managementLink) });
  await browser.close();
}

console.log(JSON.stringify(results, null, 2));
