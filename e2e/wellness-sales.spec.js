import { expect, test } from '@playwright/test';

for (const viewport of [{width:360,height:800},{width:390,height:844},{width:768,height:1024},{width:1440,height:900}]) {
  test(`wellness sales booking and responsive view at ${viewport.width}px`, async ({ page }) => {
    await page.setViewportSize(viewport);
    await page.goto('/sales/wellness?name=Sage%20%26%20Root');
    await expect(page).toHaveURL(/industry=wellness/);
    await expect(page.locator('[data-industry="wellness"]')).toBeVisible();
    await expect(page.getByText('דיקור סיני').first()).toBeVisible();

    await page.getByRole('button', { name: '09:00' }).first().click();
    await page.getByLabel('שם לקוח דמו').fill('לקוח רפואה משלימה בדמו');
    await page.getByTestId('wellness-confirm').click();
    await expect(page.getByRole('heading', { name: 'פגישת הטיפול נקבעה' }).or(page.getByRole('heading', { name: 'פגישת הטיפול נקבעה!' }))).toBeVisible();
    await expect(page.getByText(/אישור נוכחות.*דמו/)).toBeVisible();
    await page.getByRole('button', { name: 'אישור הגעה בדמו' }).click();
    await expect(page.getByText('נוכחות אושרה בדמו')).toBeVisible();

    await page.getByRole('button', { name: /לוח הבעלים/ }).click();
    if (viewport.width < 640) {
      const nav = page.locator('details').filter({hasText:'ניווט ניהול'}).first();
      if (!(await nav.evaluate((element)=>element.open))) await nav.locator('summary').click();
    }
    await page.getByRole('button', { name:'התראות', exact:true }).click();
    await expect(page.getByRole('heading', { name:'מרכז התראות' })).toBeVisible();
    expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);

    const whatsapp = page.locator('a[href^="https://wa.me/972545810415"]').first();
    await expect(whatsapp).toHaveAttribute('href', /972545810415/);
  });
}
