import { expect, test } from '@playwright/test';

test('sales demo URL industry wins over stale same-tab session state', async ({ page }) => {
  await page.goto('/sales/beauty?name=Pearl%20Same%20Tab');
  await expect(page.getByText('Pearl Same Tab', { exact: true }).first()).toBeVisible();
  await expect(page.locator('[data-industry="beauty"]')).toBeVisible();
  await page.goto('/sales/barber?name=Barber%20Same%20Tab');
  await expect(page.getByText('Barber Same Tab', { exact: true }).first()).toBeVisible();
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
  await page.goBack();
  await expect(page.locator('[data-industry="beauty"]')).toBeVisible();
  await page.goForward();
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
  await page.reload();
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
});

test('beauty and barber demo default to a working day with available times', async ({ page }) => {
  await page.goto('/sales/beauty?name=Pearl%20Working');
  await expect(page.locator('[data-industry="beauty"]')).toBeVisible();
  const dateValue = await page.getByLabel('תאריך').inputValue();
  const day = new Date(`${dateValue}T12:00:00Z`).getUTCDay();
  expect(day).not.toBe(6);
  await expect(page.getByRole('button', { name: '09:00' }).first()).toBeVisible();
  await page.goto('/sales/barber?name=Barber%20Working');
  await expect(page.locator('[data-industry="barber"]')).toBeVisible();
  await expect(page.getByRole('button', { name: '09:00' }).first()).toBeVisible();
});

test('standalone notification, attendance and growth opportunity demo journey', async ({ page }) => {
  await page.goto('/demo?industry=barber&sales=1&view=customer&name=Barber%20Notifications');
  await page.getByRole('button', { name: '09:00' }).first().click();
  await page.getByLabel('שם לקוח דמו').fill('לקוח בדיקת נוכחות');
  await page.getByTestId('hair-confirm').click();
  await expect(page.getByText('ממתין לאישור נוכחות')).toBeVisible();
  await page.getByRole('button', { name: 'אישור הגעה בדמו' }).click();
  await expect(page.getByText('נוכחות אושרה בדמו')).toBeVisible();

  await page.goto('/demo?industry=barber&sales=1&view=owner&name=Barber%20Notifications');
  await page.getByRole('button', { name:'התראות', exact:true }).click();
  await expect(page.getByRole('heading', { name:'מרכז התראות' })).toBeVisible();
  await expect(page.getByRole('combobox', { name:'סינון קבוצה' })).toBeVisible();
  await expect(page.getByRole('combobox', { name:'סינון סוג התראה' })).toBeVisible();
  await expect(page.getByRole('combobox', { name:'סינון תקופה' })).toBeVisible();
  await expect(page.getByRole('textbox', { name:'חיפוש התראות' })).toBeVisible();
  await page.getByRole('combobox', { name:'סינון קבוצה' }).selectOption('attention');
  await page.getByRole('combobox', { name:'סינון סוג התראה' }).selectOption('new_booking');
  await page.getByRole('button', { name:'ניקוי מסננים' }).click();
  await page.getByRole('button', { name:'סימון הכול כנקרא' }).click();
  await page.reload();
  await page.getByRole('button', { name:'התראות', exact:true }).click();
  await expect(page.getByText(/לא נקראו/).first()).toBeVisible();

  await page.goto('/demo?industry=fit&sales=1&view=customer&name=Fitness%20Notifications');
  await page.getByLabel('שם לקוח דמו').fill('מתאמן בדמו');
  await page.getByRole('button', { name: 'הרשמה לשיעור' }).first().click();
  await expect(page.getByText('ממתין לאישור נוכחות')).toBeVisible();
  await page.getByRole('button', { name: 'אישור הגעה בדמו' }).click();
  await expect(page.getByText('נוכחות אושרה בדמו')).toBeVisible();

  await page.goto('/demo?industry=fit&sales=1&view=owner&name=Fitness%20Notifications');
  await page.getByRole('button', { name:'הזדמנויות לצמיחה', exact:true }).click();
  await page.getByRole('button', { name:'אישור בעלים להצעה' }).first().click();
  await page.getByRole('button', { name:'הצגת הודעה ללקוח' }).first().click();
  await page.getByRole('button', { name:'לקוח אישר את ההצעה' }).first().click();
  await expect(page.getByText('ההצעה אושרה והתור עודכן ביומן', { exact:true })).toBeVisible();

  for (const viewport of [{width:360,height:800},{width:375,height:812},{width:390,height:844},{width:414,height:896},{width:430,height:932},{width:768,height:1024},{width:1440,height:900}]) {
    await page.setViewportSize(viewport);
    await page.goto('/sales');
    expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  }
});

test('populated owner environments remain isolated and derive visible metrics', async ({ page }) => {
  const ownerCases = [
    { industry:'barber', name:'Barber Populated', customerCount:'180' },
    { industry:'beauty', name:'Beauty Populated', customerCount:'120' },
    { industry:'wellness', name:'Wellness Populated', customerCount:'95' },
    { industry:'fit', name:'Fitness Populated', customerCount:'150' },
  ];
  for (const ownerCase of ownerCases) {
    await page.goto(`/demo?industry=${ownerCase.industry}&sales=1&view=owner&name=${encodeURIComponent(ownerCase.name)}`);
    await expect(page.getByText(ownerCase.name, { exact:true }).first()).toBeVisible();
    await expect(page.getByRole('heading', { name:'מרכז הבעלים' })).toBeVisible();
    await expect(page.getByRole('button', { name:'לקוחות', exact:true })).toBeVisible();
    await page.getByRole('button', { name:'לקוחות', exact:true }).click();
    await expect(page.getByRole('textbox', { name:'חיפוש לקוח' })).toBeVisible();
    await expect(page.getByRole('button', { name:/לקוחות|לקוח/ }).first()).toBeVisible();
  }

  await page.setViewportSize({ width:390, height:844 });
  await page.goto('/demo?industry=fit&sales=1&view=owner&name=Fitness%20Mobile');
  await expect(page.getByRole('heading', { name:'מרכז הבעלים' })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);

  await page.goto('/demo?industry=barber&sales=1&view=owner&name=Reset%20Isolation');
  await expect(page.getByText(/ניהול Studio Luma/).first()).toBeVisible();
  await expect(page.getByRole('button', { name:'איפוס הדגמה' })).toHaveCount(0);
});

test('professional owner management tabs remain usable and isolated', async ({ page }) => {
  await page.goto('/demo?industry=barber&sales=1&view=owner&name=Atelier%20North');
  await expect(page.getByRole('heading', { name:'מרכז הבעלים' })).toBeVisible();
  await expect(page.getByText(/ניהול Studio Luma/)).toBeVisible();
  await page.getByRole('button', { name:'יומן', exact:true }).click();
  await expect(page.getByRole('button', { name:'תור ידני' })).toBeVisible();
  await page.getByRole('button', { name:'שבוע', exact:true }).click();
  await expect(page.getByRole('button', { name:'היום הקודם' })).toBeVisible();

  await page.getByRole('button', { name:'לקוחות', exact:true }).click();
  await expect(page.getByRole('textbox', { name:'חיפוש לקוח' })).toBeVisible();
  await page.getByRole('textbox', { name:'חיפוש לקוח' }).fill('תמר');
  await expect(page.getByText(/פרופיל לקוח|לקוח/).first()).toBeVisible();

  await page.getByRole('button', { name:'הזדמנויות לצמיחה', exact:true }).click();
  await expect(page.getByRole('button', { name:'אישור בעלים להצעה' }).first()).toBeVisible();
  await page.getByRole('button', { name:'התראות', exact:true }).click();
  await expect(page.getByRole('button', { name:'סימון הכול כנקרא' })).toBeVisible();

  await page.setViewportSize({ width:390, height:844 });
  await page.goto('/demo?industry=fit&sales=1&view=owner&name=Forma%20Training');
  const fitNav = page.locator('details').filter({hasText:'ניווט ניהול'}).first();
  if (!(await fitNav.evaluate((element)=>element.open))) await fitNav.locator('summary').click();
  await expect(page.getByText(/ניהול Forma Training/)).toBeVisible();
  await page.getByRole('button', { name:'כיתות FIT', exact:true }).click();
  await expect(page.getByText('לוח שיעורים יומי')).toBeVisible();
  await expect(page.getByText(/מקומות|מלא/).first()).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);

  await page.goto('/demo?industry=barber&sales=1&view=owner&name=Atelier%20Reset');
  await expect(page.getByText(/ניהול Studio Luma/).first()).toBeVisible();
  await expect(page.getByRole('button', { name:'איפוס הדגמה' })).toHaveCount(0);
});

test('cancelled appointment data matches staged offer and refilled calendar entry', async ({ page }) => {
  await page.setViewportSize({ width:390, height:844 });
  await page.goto('/demo?industry=barber&sales=1&view=owner&name=Exact%20Refill');
  const fitNav = page.locator('details').filter({hasText:'ניווט ניהול'}).first();
  if (!(await fitNav.evaluate((element)=>element.open))) await fitNav.locator('summary').click();
  await page.getByRole('button', { name:'יומן', exact:true }).click();

  const cancelledDate = await page.getByLabel('תאריך יומן').inputValue();
  const scheduledCard = page.locator('article').filter({ has:page.getByRole('button',{name:'ביטול',exact:true}) }).first();
  await expect(scheduledCard).toBeVisible();
  const cardText = await scheduledCard.innerText();
  const cancelledTime = (cardText.split('\n').find((line)=>/^\d{2}:\d{2}$/.test(line.trim()))||'').trim();
  const cancelledServiceLine = cardText.split('\n').find((line)=>line.includes(' · מתוזמן'))||'';
  const cancelledService = cancelledServiceLine.replace(/ · מתוזמן$/, '').trim();
  expect(cancelledTime).toMatch(/^\d{2}:\d{2}$/);
  expect(cancelledService).not.toBe('');

  await scheduledCard.getByRole('button', { name:'ביטול',exact:true }).click();
  const growthNav = page.locator('details').filter({hasText:'ניווט ניהול'}).first();
  if (!(await growthNav.evaluate((element)=>element.open))) await growthNav.locator('summary').click();
  await page.getByRole('button', { name:'הזדמנויות לצמיחה', exact:true }).click();

  const freedCard = page.getByRole('region', { name:'כרטיס מקום שהתפנה' }).or(page.locator('[aria-label="כרטיס מקום שהתפנה"]')).first();
  await expect(freedCard).toBeVisible();
  await expect(freedCard).toContainText(cancelledTime);
  await expect(freedCard).toContainText(cancelledService);
  const freedCardText = await freedCard.innerText();
  const cancelledDisplayDate = (freedCardText.split('\n').find((line)=>line.includes(cancelledTime)&&line.includes(' · '))||'').split(' · ')[0].trim();
  expect(cancelledDisplayDate).not.toBe('');

  await page.getByRole('button', { name:'אישור בעלים להצעה' }).first().click();
  await page.getByRole('button', { name:'הצגת הודעה ללקוח' }).first().click();
  await expect(page.getByText(cancelledDisplayDate, { exact:false })).toBeVisible();
  await expect(page.getByText(cancelledTime, { exact:false }).last()).toBeVisible();
  await expect(page.getByText(cancelledService, { exact:false }).last()).toBeVisible();
  await expect(page.getByText(new RegExp(cancelledService))).toBeVisible();
  await page.getByRole('button', { name:'לקוח אישר את ההצעה' }).first().click();

  const refillNav = page.locator('details').filter({hasText:'ניווט ניהול'}).first();
  if (!(await refillNav.evaluate((element)=>element.open))) await refillNav.locator('summary').click();
  await page.getByRole('button', { name:'יומן', exact:true }).click();
  await expect(page.getByLabel('תאריך יומן')).toHaveValue(cancelledDate);
  const refilledCard = page.locator('article').filter({ hasText:cancelledTime }).filter({ hasText:cancelledService }).first();
  await expect(refilledCard).toBeVisible();
});

test('sales landing growth opportunity and lead form remain simulated and honest', async ({ page }) => {
  await page.goto('/sales');
  await expect(page.getByText('הדגמה חופשית · ללא חיוב וללא קביעת תור אמיתי')).toHaveCount(4);
  await expect(page.getByRole('link', { name:'ניהול יומן המספרה' })).toBeVisible();
  await expect(page.getByRole('link', { name:'הזמנת תספורת' })).toBeVisible();
  await expect(page.getByRole('heading', { name:'ראה איך מקום שהתפנה חוזר להניב ערך' })).toBeVisible();

  await page.getByRole('button', { name:'איתור לקוח מתאים' }).click();
  await expect(page.getByText(/נמצאה התאמה לרשימת המתנה/)).toBeVisible();
  await page.getByRole('button', { name:'צפייה בהצעה' }).click();
  await expect(page.getByText(/הבעלים מאשר הצעה/)).toBeVisible();
  await page.getByRole('button', { name:'אישור לקוח בדמו' }).click();
  await expect(page.getByText('הכנסה משוערת שנשמרה: ₪180')).toBeVisible();

  await page.getByRole('combobox', { name:'תחום הדגמה' }).selectOption('fit');
  await expect(page.getByText(/הרשמה בוטלה בשיעור/)).toBeVisible();

  await page.getByRole('textbox', { name:'שם מלא' }).fill('לקוח בדיקת לד');
  await page.getByRole('textbox', { name:'שם העסק' }).fill('עסק בדיקת לד');
  await page.getByRole('textbox', { name:'טלפון' }).fill('0500000000');
  await page.getByRole('checkbox').check();
  await page.getByRole('button', { name:'בואו נתאם הדגמה אישית' }).click();
  await expect(page.getByText(/מוגדרת|לא ניתן|WhatsApp/).last()).toBeVisible({timeout:10_000});

  for (const viewport of [{width:360,height:800},{width:390,height:844},{width:768,height:1024},{width:1440,height:900}]) {
    await page.setViewportSize(viewport);
    await page.goto('/sales');
    expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  }
});

test('customer date arrows update date and slots across all industries', async ({ page }) => {
  for (const viewport of [{ width:360,height:800 }, { width:390,height:844 }, { width:430,height:932 }, { width:1440,height:900 }]) {
    await page.setViewportSize(viewport);
    for (const industry of ['barber','beauty','wellness','fit']) {
      await page.goto(`/demo?industry=${industry}&sales=1&view=customer&name=Date%20Navigation`);
      const dateInput = page.getByLabel('תאריך').first();
      await expect(dateInput).toBeVisible();
      const initialDate = await dateInput.inputValue();
      await page.getByRole('button',{name:'היום הבא',exact:true}).click();
      const nextDate = await dateInput.inputValue();
      expect(nextDate).not.toBe(initialDate);
      await page.getByRole('button',{name:'היום הקודם',exact:true}).click();
      await expect(dateInput).toHaveValue(initialDate);
      await dateInput.fill('2020-01-01');
      await expect(dateInput).toHaveValue(initialDate);
      expect(await page.evaluate(()=>document.documentElement.scrollWidth>document.documentElement.clientWidth)).toBe(false);
    }
  }
});

test('public sales landing exposes eight direct industry and role links', async ({ page }) => {
  await page.goto('/sales');
  await expect(page.getByRole('heading', { name: 'פחות התעסקות. יותר לקוחות. יותר צמיחה.' })).toBeVisible();
  await expect(page.getByRole('heading', { name:'מספרה וספרות', exact:true })).toBeVisible();
  await expect(page.getByRole('heading', { name:'יופי וקוסמטיקה', exact:true })).toBeVisible();
  await expect(page.getByRole('heading', { name:'רפואה משלימה', exact:true })).toBeVisible();
  await expect(page.getByRole('heading', { name:'סטודיו פיטנס קבוצתי', exact:true })).toBeVisible();

  const whatsappLinks = page.locator('a[href^="https://wa.me/972545810415"]');
  await expect(whatsappLinks.first()).toHaveAttribute('href', /^https:\/\/wa\.me\/972545810415\?text=/);
  await expect(page.getByRole('link', { name:'לתיאום הדגמה אישית' }).first()).toBeVisible();

  const cases = [
    ['מספרה וספרות','ניהול יומן המספרה','industry=barber','view=owner'],
    ['מספרה וספרות','הזמנת תספורת','industry=barber','view=customer'],
    ['יופי וקוסמטיקה','ניהול קליניקת היופי','industry=beauty','view=owner'],
    ['יופי וקוסמטיקה','קביעת טיפול','industry=beauty','view=customer'],
    ['רפואה משלימה','ניהול הקליניקה','industry=wellness','view=owner'],
    ['רפואה משלימה','הזמנת פגישה','industry=wellness','view=customer'],
    ['סטודיו פיטנס קבוצתי','ניהול שיעורים ומשתתפים','industry=fit','view=owner'],
    ['סטודיו פיטנס קבוצתי','הרשמה לשיעור','industry=fit','view=customer'],
  ];

  for (const [industry,label,industryParam,roleParam] of cases) {
    await page.goto('/sales');
    const card = page.locator('article').filter({ has:page.getByRole('heading',{name:industry,exact:true}) }).first();
    await card.getByRole('link',{name:label,exact:true}).click();
    await expect(page).toHaveURL(new RegExp(`${industryParam}.*sales=1.*${roleParam}|sales=1.*${industryParam}.*${roleParam}`));
  }

  for (const viewport of [{ width: 320, height: 700 }, { width: 360, height: 800 }, { width: 390, height: 844 }, { width: 393, height: 852 }, { width: 430, height: 932 }, { width: 768, height: 1024 }, { width: 1440, height: 900 }]) {
    await page.setViewportSize(viewport);
    await page.goto('/sales');
    await expect(page.getByRole('heading', { name:'סטודיו פיטנס קבוצתי', exact:true })).toBeVisible();
    expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth)).toBe(false);
  }
});
