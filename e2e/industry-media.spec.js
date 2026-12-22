import { test, expect } from '@playwright/test';

async function setReadability(page) {
  await page.setViewportSize({ width: 390, height: 844 });
}

for (const industry of ['barber','beauty','wellness','fit']) {
  test(`video: ${industry} customer, confirmation, owner and Smart Growth`, async ({ page }) => {
    await setReadability(page);
    await page.goto(`/demo?industry=${industry}&sales=1&view=customer&name=${industry}%20Industry%20Video`);
    await expect(page.locator(`[data-industry="${industry}"]`)).toBeVisible();

    if (industry === 'fit') {
      await page.getByLabel('שם לקוח דמו').fill('מתאמן וידאו');
      await page.getByRole('button', { name: 'הרשמה לשיעור' }).nth(2).click();
      await expect(page.getByRole('heading', { name: 'המקום שלך שמור' })).toBeVisible();
    } else {
      await page.getByRole('button', { name: '10:00' }).or(page.getByRole('button', { name: '09:00' }).first()).first().click();
      await page.getByLabel('שם לקוח דמו').fill('לקוח וידאו');
      if (industry === 'barber') await page.getByTestId('hair-confirm').click();
      else if (industry === 'beauty') await page.getByRole('button', { name: 'לאישור הטיפול' }).click();
      else await page.getByTestId('wellness-confirm').click();
    }

    await page.waitForTimeout(1200);
    await page.getByRole('button', { name: /לוח הבעלים/ }).click();
    await expect(page.getByText('מרכז התראות · הדגמה')).toBeVisible();
    await expect(page.getByText('Smart Fill · הדגמה')).toBeVisible();
    await page.waitForTimeout(2500);
  });
}
