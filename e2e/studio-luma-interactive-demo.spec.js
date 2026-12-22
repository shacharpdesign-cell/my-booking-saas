import { expect, test } from '@playwright/test';

function nextSundayDate() {
  const date = new Date();
  date.setUTCDate(date.getUTCDate() + 7);
  while (date.getUTCDay() !== 0) date.setUTCDate(date.getUTCDate() + 1);
  return date.toISOString().slice(0, 10);
}

test('demo admin creates isolated businesses and persists them across refresh', async ({ page }) => {
  await page.goto('/demo');
  await page.evaluate(() => sessionStorage.clear());
  await page.reload();
  await page.getByRole('button', { name: '5. מבט מנהל' }).click();
  await page.getByRole('button', { name: 'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Salon North');
  await page.getByLabel('כתובת לעמוד העסק').fill('salon-north');
  await page.getByLabel('פרטי קשר').fill('owner@salon.test');
  await page.getByLabel('סוג העסק').selectOption('barber');
  await page.getByRole('button', { name: 'יצירת העסק השמור בדמו' }).click();
  await expect(page.getByRole('heading', { name: 'Salon North' })).toBeVisible();

  const salonCard = page.getByRole('article').filter({ hasText:'Salon North' });
  await salonCard.getByRole('button', { name: 'עמוד לקוח' }).click();
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
  await page.getByLabel('תאריך').fill(nextSundayDate());
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByTestId('hair-confirm').click();
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();
  await page.getByRole('button', { name: 'קביעת תור נוסף' }).click();
  await page.getByRole('button', { name: '3. לוח הבעלים' }).click();
  await expect(page.getByRole('heading', { name: 'Salon North' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'שינוי מועד דמו' })).toBeVisible();
  await page.getByRole('button', { name: 'שינוי מועד דמו' }).click();
  await expect(page.getByRole('status')).toContainText('המועד שונה');
  await page.getByRole('button', { name: 'ביטול דמו' }).click();
  await expect(page.getByRole('status')).toContainText('והזמן חזר להיות זמין');

  await page.reload();
  await page.getByRole('button', { name: '5. מבט מנהל' }).click();
  await expect(page.getByRole('heading', { name: 'Salon North' })).toBeVisible();

  await page.getByRole('button', { name: 'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Pearl Beauty');
  await page.getByLabel('כתובת לעמוד העסק').fill('pearl-beauty');
  await page.getByLabel('פרטי קשר').fill('owner@beauty.test');
  await page.getByLabel('סוג העסק').selectOption('beauty');
  await page.getByRole('button', { name: 'יצירת העסק השמור בדמו' }).click();
  await expect(page.getByRole('heading', { name: 'Pearl Beauty' })).toBeVisible();

  const beautyCard = page.getByRole('article').filter({ hasText:'Pearl Beauty' });
  await beautyCard.getByRole('button', { name: 'עמוד לקוח' }).click();
  await expect(page.locator('[data-industry="beauty"]')).toBeVisible();

  await page.getByRole('button', { name: '5. מבט מנהל' }).click();
  await page.getByRole('button', { name: 'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Forma North');
  await page.getByLabel('כתובת לעמוד העסק').fill('forma-north');
  await page.getByLabel('פרטי קשר').fill('owner@fit.test');
  await page.getByLabel('סוג העסק').selectOption('trainer');
  await page.getByRole('button', { name: 'יצירת העסק השמור בדמו' }).click();
  await expect(page.getByRole('heading', { name: 'Forma North' })).toBeVisible();
  await page.screenshot({ path:'test-results/demo-admin-created-businesses-desktop.png', fullPage:true });

  const trainerCard = page.getByRole('article').filter({ hasText:'Forma North' });
  await trainerCard.getByRole('button', { name: 'עמוד לקוח' }).click();
  await expect(page.locator('[data-industry="fit"]')).toBeVisible();
});

test('premium beauty clinic completes booking, rescheduling and cancellation', async ({ page }) => {
  await page.goto('/demo');
  await page.evaluate(() => sessionStorage.clear());
  await page.reload();
  await page.getByRole('button', { name: '5. מבט מנהל' }).click();
  await page.getByRole('button', { name: 'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Pearl Skin Clinic');
  await page.getByLabel('כתובת לעמוד העסק').fill('pearl-skin');
  await page.getByLabel('פרטי קשר').fill('hello@pearl.test');
  await page.getByLabel('כתובת פיזית').fill('רוטשילד 12, תל אביב');
  await page.getByLabel('סוג העסק').selectOption('beauty');
  await page.getByRole('button', { name: 'יצירת העסק השמור בדמו' }).click();
  const card = page.getByRole('article').filter({ hasText:'Pearl Skin Clinic' });
  await card.getByRole('button', { name: 'עמוד לקוח' }).click();

  await expect(page.locator('[data-industry="beauty"]')).toBeVisible();
  await expect(page.getByText('Pearl Skin Clinic', { exact:true }).first()).toBeVisible();
  await expect(page.getByRole('button', { name:'ניקוי עמוק לפנים' })).toBeVisible();
  await page.getByRole('button', { name:'ניקוי עמוק לפנים' }).click();
  await page.getByLabel('תאריך').fill(nextSundayDate());
  await expect(page.getByRole('button', { name:'13:00' })).toHaveCount(0);
  await expect(page.getByRole('button', { name:'14:00' })).toBeVisible();
  await page.getByRole('button', { name:'09:00' }).click();
  await page.getByLabel('שם לקוח דמו').fill('לקוחה דמו');
  await page.getByLabel('טלפון דמו').fill('0500000000');

  await page.screenshot({ path:'test-results/beauty-clinic-desktop.png', fullPage:true });
  await page.setViewportSize({ width:390, height:844 });
  await page.screenshot({ path:'test-results/beauty-clinic-mobile.png', fullPage:true });
  for (const viewport of [{width:360,height:800},{width:390,height:844},{width:768,height:1024},{width:1440,height:900}]) {
    await page.setViewportSize(viewport);
    expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  }

  await page.setViewportSize({ width:1440,height:900 });
  await page.getByRole('button', { name:'לאישור הטיפול' }).click();
  await expect(page.getByRole('heading', { name:'המפגש שלך נקבע' })).toBeVisible();
  await page.screenshot({ path:'test-results/beauty-clinic-success-desktop.png', fullPage:true });
  await page.setViewportSize({ width:390,height:844 });
  await page.screenshot({ path:'test-results/beauty-clinic-success-mobile.png', fullPage:true });

  await page.setViewportSize({ width:1440,height:900 });
  await page.getByRole('button', { name:'שינוי מועד דמו' }).click();
  await expect(page.getByRole('status')).toContainText('המועד שונה');
  await page.getByRole('button', { name:'ביטול דמו' }).click();
  await expect(page.getByRole('status')).toContainText('והזמן חזר להיות זמין');

  await page.getByRole('button', { name:'ביטול דמו' }).click();
  await expect(page.getByRole('status')).toContainText('והזמן חזר להיות זמין');

  await page.getByRole('button', { name:'5. מבט מנהל' }).click();
  await page.getByRole('button', { name:'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Luma Skin House');
  await page.getByLabel('כתובת לעמוד העסק').fill('luma-skin-house');
  await page.getByLabel('פרטי קשר').fill('care@luma.test');
  await page.getByLabel('כתובת פיזית').fill('בן יהודה 25, תל אביב');
  await page.getByLabel('סוג העסק').selectOption('beauty');
  await page.getByLabel('טיפול Beauty 1').fill('פיגמנטציה מותאמת אישית');
  await page.getByLabel('משך הטיפול 1 (דקות)').fill('80');
  await page.getByLabel('מחיר הטיפול 1 (₪)').fill('590');
  await page.getByRole('button', { name:'יצירת העסק השמור בדמו' }).click();

  const lumaCard = page.getByRole('article').filter({ hasText:'Luma Skin House' });
  await lumaCard.getByRole('button', { name:'עמוד לקוח' }).click();
  await expect(page.getByText('Luma Skin House', { exact:true }).first()).toBeVisible();
  const customService = page.getByRole('button', { name:/פיגמנטציה מותאמת אישית/ });
  await expect(customService).toBeVisible();
  await expect(customService).toContainText('80 דקות');
  await expect(page.getByText('רוטשילד 12, תל אביב')).toHaveCount(0);
  await expect(page.getByText('בן יהודה 25, תל אביב')).toBeVisible();
});

test('Premium hair studio remains responsive at target viewports', async ({ page }) => {
  await page.goto('/demo');
  await page.evaluate(() => sessionStorage.clear());
  await page.reload();
  await page.getByRole('button', { name: '2. הזמנה ללקוח' }).click();
  await page.getByRole('button', { name: /BARBER/ }).click();

  for (const viewport of [
    { width: 360, height: 800 },
    { width: 390, height: 844 },
    { width: 768, height: 1024 },
    { width: 1440, height: 900 },
  ]) {
    await page.setViewportSize(viewport);
    await expect(page.locator('[data-industry="barber"]')).toBeVisible();
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth);
    expect(overflow).toBe(false);
  }
});

test('Studio Luma demo and public page do not overflow at target viewports', async ({ page }) => {
  for (const viewport of [
    { width: 360, height: 800 },
    { width: 390, height: 844 },
    { width: 768, height: 1024 },
    { width: 1440, height: 900 },
  ]) {
    await page.setViewportSize(viewport);
    await page.goto('/demo');
    await expect(page.getByRole('heading', { name: 'הדגמת המערכת' })).toBeVisible();
    const demoOverflow = await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth);
    expect(demoOverflow).toBe(false);

    await page.goto('/studio-luma-demo');
    await expect(page.getByRole('heading', { level: 1, name: 'Studio Luma' })).toBeVisible();
    const publicOverflow = await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth);
    expect(publicOverflow).toBe(false);
  }
});

test('Studio Luma industry designs preserve isolated bookings and FIT registrations', async ({ page }) => {
  await page.goto('/demo');
  await page.evaluate(() => sessionStorage.clear());
  await page.reload();
  await page.getByRole('button', { name: '2. הזמנה ללקוח' }).click();

  const date = nextSundayDate();

  await page.getByRole('button', { name: /BARBER/ }).click();
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
  await page.getByLabel('תאריך').fill(date);
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByLabel('שם לקוח דמו').fill('לקוח ספרות');
  await page.screenshot({ path: 'test-results/studio-luma-barber-desktop.png', fullPage: true });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.screenshot({ path: 'test-results/studio-luma-barber-mobile.png', fullPage: true });
  expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.getByTestId('hair-confirm').click();
  await expect(page.getByRole('status')).toContainText('ההזמנה הדמו נוצרה');
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();
  await page.screenshot({ path: 'test-results/studio-luma-hair-studio-success-desktop.png', fullPage: true });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.screenshot({ path: 'test-results/studio-luma-hair-studio-success-mobile.png', fullPage: true });
  await page.setViewportSize({ width: 1440, height: 900 });

  await page.getByRole('button', { name: /BEAUTY/ }).click();
  await expect(page.locator('[data-industry="beauty"]')).toBeVisible();
  await page.getByLabel('תאריך').fill(date);
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByLabel('שם לקוח דמו').fill('לקוחה יופי');
  await page.screenshot({ path: 'test-results/studio-luma-beauty-desktop.png', fullPage: true });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.screenshot({ path: 'test-results/studio-luma-beauty-mobile.png', fullPage: true });
  expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.getByRole('button', { name: 'לאישור הטיפול' }).click();
  await expect(page.getByRole('status')).toContainText('ההזמנה הדמו נוצרה');

  await page.getByRole('button', { name: /FIT/ }).click();
  await expect(page.locator('[data-industry="fit"]')).toBeVisible();
  await expect(page.locator('[data-industry="fit"][data-fit-hydrated="true"]')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Studio Luma' })).toBeVisible();
  await page.getByLabel('שם לקוח דמו').fill('מתאמן/ת דמו');
  await page.screenshot({ path: 'test-results/studio-luma-fit-desktop.png', fullPage: true });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.screenshot({ path: 'test-results/studio-luma-fit-mobile.png', fullPage: true });
  expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.getByTestId('fit-register-reformer').click();
  await expect(page.getByRole('heading', { name: 'המקום שלך שמור' })).toBeVisible();
  await expect(page.getByRole('status')).toContainText('נרשמתם לשיעור הדמו');

  await page.getByRole('button', { name: '3. לוח הבעלים' }).click();
  await expect(page.getByRole('heading', { name: 'Studio Luma' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'ביטול הרשמה דמו' })).toBeVisible();
  await page.getByRole('button', { name: 'ביטול הרשמה דמו' }).click();
  await expect(page.getByRole('status')).toContainText('המקום חזר להיות זמין');
  const cancelledIds = await page.evaluate(() => JSON.parse(sessionStorage.getItem('my-booking-demo-fit-registrations-v1') || '{}'));
  expect(Object.values(cancelledIds).every((ids) => !Array.isArray(ids) || !ids.includes('fit-1'))).toBe(true);

  await page.getByRole('button', { name: '2. הזמנה ללקוח' }).click();
  await page.getByRole('button', { name: /BARBER/ }).click();
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
  await expect(page.getByLabel('תאריך')).toHaveValue(date);
});

test('premium fitness businesses remain isolated and enforce capacity', async ({ page }) => {
  await page.goto('/demo');
  await page.evaluate(() => sessionStorage.clear());
  await page.reload();
  await page.getByRole('button', { name: '5. מבט מנהל' }).click();

  await page.getByRole('button', { name: 'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Forma North');
  await page.getByLabel('כתובת לעמוד העסק').fill('forma-north');
  await page.getByLabel('פרטי קשר').fill('hello@forma.test');
  await page.getByLabel('כתובת פיזית').fill('דרך הברזל 18, תל אביב');
  await page.getByLabel('סוג העסק').selectOption('trainer');
  await page.getByRole('button', { name: 'יצירת העסק השמור בדמו' }).click();

  const formaCard = page.getByRole('article').filter({ hasText:'Forma North' });
  await formaCard.getByRole('button', { name: 'עמוד לקוח' }).click();
  await expect(page.locator('[data-industry="fit"]')).toBeVisible();
  await expect(page.locator('[data-industry="fit"][data-fit-hydrated="true"]')).toBeVisible();
  await expect(page.getByText('Power Reformer', { exact:true }).first()).toBeVisible();
  await expect(page.getByText('Strength 45', { exact:true }).first()).toBeVisible();
  await expect(page.getByText('השיעור מלא', { exact:true })).toBeVisible();
  await expect(page.getByText('דרך הברזל 18, תל אביב', { exact:true })).toBeVisible();

  await page.setViewportSize({ width:1440,height:900 });
  await page.screenshot({ path:'test-results/fitness-studio-desktop.png', fullPage:true });
  await page.setViewportSize({ width:390,height:844 });
  await page.screenshot({ path:'test-results/fitness-studio-mobile.png', fullPage:true });
  for (const viewport of [{width:360,height:800},{width:390,height:844},{width:768,height:1024},{width:1440,height:900}]) {
    await page.setViewportSize(viewport);
    expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  }

  await page.setViewportSize({width:1440,height:900});
  await page.getByLabel('שם לקוח דמו').fill('מתאמנת דמו');
  await page.getByLabel('טלפון דמו').fill('0500000000');
  await page.getByTestId('fit-register-reformer').click();
  await expect(page.getByRole('heading', { name:'המקום שלך שמור' })).toBeVisible();
  const registeredIds = await page.evaluate(() => JSON.parse(sessionStorage.getItem('my-booking-demo-fit-registrations-v1') || '{}'));
  expect(Object.values(registeredIds).some((ids) => Array.isArray(ids) && ids.includes('fit-reformer'))).toBe(true);
  await page.screenshot({ path:'test-results/fitness-registration-success-desktop.png', fullPage:true });
  await page.setViewportSize({width:390,height:844});
  await page.screenshot({ path:'test-results/fitness-registration-success-mobile.png', fullPage:true });
  await page.setViewportSize({width:1440,height:900});
  await page.getByRole('button', { name:'שינוי שיעור דמו' }).click();
  await expect(page.getByRole('status')).toContainText('ההרשמה שונתה');
  const rescheduledIds = await page.evaluate(() => JSON.parse(sessionStorage.getItem('my-booking-demo-fit-registrations-v1') || '{}'));
  expect(Object.values(rescheduledIds).some((ids) => Array.isArray(ids) && ids.includes('fit-mobility'))).toBe(true);

  await page.reload();
  await page.getByRole('button', { name:'5. מבט מנהל' }).click();
  await expect(page.getByRole('heading', { name:'Forma North' })).toBeVisible();
  await page.getByRole('article').filter({hasText:'Forma North'}).getByRole('button', { name:'עמוד לקוח' }).click();
  await expect(page.locator('[data-industry="fit"]')).toBeVisible();
  await expect(page.locator('[data-industry="fit"][data-fit-hydrated="true"]')).toBeVisible();
  await expect(page.getByText('נרשמתם לשיעור', {exact:true}).first()).toBeVisible();

  await page.getByRole('button', { name:'5. מבט מנהל' }).click();
  await page.getByRole('button', { name:'הוספת עסק דמו' }).click();
  await page.getByLabel('שם העסק').fill('Pulse South');
  await page.getByLabel('כתובת לעמוד העסק').fill('pulse-south');
  await page.getByLabel('פרטי קשר').fill('hello@pulse.test');
  await page.getByLabel('סוג העסק').selectOption('trainer');
  await page.getByRole('button', { name:'יצירת העסק השמור בדמו' }).click();
  const pulseCard = page.getByRole('article').filter({ hasText:'Pulse South' });
  await pulseCard.getByRole('button', { name:'עמוד לקוח' }).click();
  await expect(page.getByRole('heading', { name:'Pulse South' })).toBeVisible();
  await expect(page.getByText('נרשמתם לשיעור', { exact:true })).toHaveCount(0);
});

test('Studio Luma browser-only demo completes a guided booking journey', async ({ page }) => {
  await page.goto('/demo');
  await page.evaluate(() => sessionStorage.clear());
  await page.reload();

  await expect(page.getByRole('heading', { name: 'הדגמת המערכת' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'איפוס הדגמה' })).toBeVisible();

  await page.getByRole('button', { name: '1. הגדרת העסק' }).click();
  await page.getByLabel('שם השירות').first().fill('תספורת נשים דמו');
  await page.getByRole('button', { name: '2. הזמנה ללקוח' }).click();

  const date = nextSundayDate();
  await page.getByLabel('תאריך').fill(date);
  await expect(page.getByRole('button', { name: '09:00' })).toBeVisible();
  await expect(page.getByRole('button', { name: '13:00' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: '13:30' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: '14:00' })).toBeVisible();
  await page.getByRole('button', { name: '09:00' }).click();
  await page.getByTestId('hair-confirm').click();
  await expect(page.getByRole('status')).toContainText('ההזמנה הדמו נוצרה');
  await expect(page.getByRole('heading', { name: 'התור נקבע בהצלחה' })).toBeVisible();
  await page.getByRole('button', { name: 'קביעת תור נוסף' }).click();

  await page.getByRole('button', { name: '2. הזמנה ללקוח' }).click();
  await page.getByLabel('תאריך').fill(date);
  await expect(page.getByRole('button', { name: '09:00' })).toHaveCount(0);

  await page.getByRole('button', { name: '3. לוח הבעלים' }).click();
  await expect(page.getByText('לקוח/ה דמו')).toBeVisible();
  await expect(page.getByRole('button', { name: 'ביטול דמו' })).toBeVisible();

  await page.getByRole('button', { name: 'ביטול דמו' }).click();
  await expect(page.getByRole('status')).toContainText('והזמן חזר להיות זמין');

  await page.getByRole('button', { name: '2. הזמנה ללקוח' }).click();
  await page.getByLabel('תאריך').fill(date);
  await expect(page.getByRole('button', { name: '09:00' })).toBeVisible();

  await page.getByRole('button', { name: '4. התנגשות וזמינות' }).click();
  await expect(page.getByText(/שעות פנויות לשירות הנבחר/)).toBeVisible();

  await page.getByRole('button', { name: '5. מבט מנהל' }).click();
  await expect(page.getByText('DEMO PLATFORM ADMIN')).toBeVisible();
  await expect(page.getByText('מבט דמו בלבד')).toBeVisible();

  await page.getByRole('button', { name: 'איפוס הדגמה' }).click();
  await expect(page.getByRole('status')).toContainText('ההדגמה אופסה');
});
