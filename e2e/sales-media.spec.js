import { test, expect } from '@playwright/test';

async function setMobile(page) {
  await page.setViewportSize({ width: 390, height: 844 });
}

test('video: booking and attendance confirmation', async ({ page }) => {
  await setMobile(page);
  await page.goto('/demo?industry=barber&sales=1&view=customer&name=Barber%20Video');
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByLabel('שם לקוח דמו').fill('לקוח בדיקת וידאו');
  await page.getByTestId('hair-confirm').click();
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();
  await expect(page.getByText('ממתין לאישור נוכחות')).toBeVisible();
  await page.getByRole('button', { name: 'אישור הגעה בדמו' }).click();
  await expect(page.getByText('נוכחות אושרה בדמו')).toBeVisible();
});

test('video: owner notification dashboard', async ({ page }) => {
  await setMobile(page);
  await page.goto('/demo?industry=barber&sales=1&view=owner&name=Barber%20Video');
  await expect(page.getByText('מרכז התראות · הדגמה')).toBeVisible();
  await expect(page.getByText('התראות הבעלים')).toBeVisible();
  await page.getByRole('button', { name: 'סימון הכול כנקרא' }).click({ timeout: 1000 }).catch(() => {});
  await expect(page.getByText('Smart Fill · הדגמה')).toBeVisible();
});

test('video: Smart Growth completion', async ({ page }) => {
  await setMobile(page);
  await page.goto('/demo?industry=barber&sales=1&view=customer&name=Barber%20Growth%20Video');
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByLabel('שם לקוח דמו').fill('לקוח Smart Growth');
  await page.getByTestId('hair-confirm').click();
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();
  await page.getByRole('button', { name: 'לוח הבעלים' }).click();
  await page.getByRole('button', { name: 'דמו: לקוח אישר הצעה' }).click();
  await expect(page.getByText(/הלקוח אישר בדמו/)).toBeVisible();
  await expect(page.getByText('הזדמנות Smart Growth הושלמה בדמו')).toBeVisible();
});

test('video: Wellness complementary medicine journey', async ({ page }) => {
  await setMobile(page);
  await page.goto('/demo?industry=wellness&sales=1&view=customer&name=Sage%20%26%20Root');
  await page.getByRole('button', { name: '10:00' }).click();
  await page.getByLabel('שם לקוח דמו').fill('לקוח הוליסטי בדמו');
  await page.getByTestId('wellness-confirm').click();
  await expect(page.getByRole('heading', { name: 'פגישת הטיפול נקבעה' })).toBeVisible();
  await page.getByRole('button', { name: 'אישור הגעה בדמו' }).click();
  await expect(page.getByText('נוכחות אושרה בדמו')).toBeVisible();
  await page.getByRole('button', { name: /לוח הבעלים/ }).click();
  await expect(page.getByText('מרכז התראות · הדגמה')).toBeVisible();
});

test('video: beauty and FIT industries', async ({ page }) => {
  await setMobile(page);
  await page.goto('/demo?industry=beauty&sales=1&view=customer&name=Beauty%20Video');
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByRole('button', { name: 'לאישור הטיפול' }).click();
  await expect(page.getByRole('heading', { name: 'המפגש שלך נקבע' })).toBeVisible();

  await page.goto('/demo?industry=fit&sales=1&view=customer&name=Fitness%20Video');
  await page.getByLabel('שם לקוח דמו').fill('מתאמן וידאו');
  await page.getByRole('button', { name: 'הרשמה לשיעור' }).nth(2).click();
  await expect(page.getByRole('heading', { name: 'המקום שלך שמור' })).toBeVisible();
  await page.getByRole('button', { name: 'ביטול הרשמה דמו' }).click();
  await expect(page.getByText(/המקום חזר להיות זמין/)).toBeVisible();
});
