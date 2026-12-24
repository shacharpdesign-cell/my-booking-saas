import fs from 'node:fs';
import crypto from 'node:crypto';
import { chromium } from '@playwright/test';

const stamp=Date.now().toString(36);
const email=`beauty-root-${stamp}@example.test`; const password=`BeautyRoot${crypto.randomBytes(10).toString('base64url')}!`; const slug=`beauty-root-${stamp}`;
const credentialPath='C:\\secure-release\\isolated-beauty-root-owner.txt';
fs.writeFileSync(credentialPath,`Email=${email}\nPassword=${password}\nSlug=${slug}\n`,{encoding:'utf8'});
const browser=await chromium.launch({headless:true});
const context=await browser.newContext({viewport:{width:390,height:844}}); const page=await context.newPage();
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await page.getByRole('button',{name:'פתיחת עסק חדש',exact:true}).click();
await page.getByLabel('שם העסק').fill(`BEAUTY Root ${stamp}`);await page.getByLabel('סוג העסק').selectOption('beauty');await page.getByLabel('כתובת לעמוד העסק').fill(slug);await page.getByLabel('כתובת אימייל').fill(email);await page.getByLabel('סיסמה').fill(password);
await page.getByRole('button',{name:'פתיחת עסק חדש',exact:true}).click();await page.waitForTimeout(2500);
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await page.getByLabel('כתובת אימייל').fill(email);await page.getByLabel('סיסמה').fill(password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});await page.waitForTimeout(1800);

await page.keyboard.press('Escape');await page.locator('nav[aria-label="ניווט תחתון"]').getByRole('button',{name:'עוד',exact:true}).click();await page.waitForTimeout(700);await page.screenshot({path:'test-results/root-beauty-more-mobile.png',fullPage:true});
await page.getByRole('button',{name:'טיפולים',exact:true}).click();await page.waitForTimeout(700);await page.getByRole('button',{name:'＋ שירות חדש',exact:true}).click();await page.getByLabel('שם הטיפול').fill('Root Facial');await page.getByLabel('משך בדקות').fill('60');await page.getByLabel('מחיר בש״ח').fill('240');await page.getByRole('button',{name:'הוספת שירות',exact:true}).click();await page.waitForTimeout(1200);await page.screenshot({path:'test-results/root-beauty-service-mobile.png',fullPage:true});

await page.getByRole('button',{name:'חשבון והגדרות'}).click();await page.getByRole('button',{name:'התנתקות'}).click();await page.waitForURL(/\/$/,{timeout:15000});
const freshContext=await browser.newContext({viewport:{width:390,height:844}});const relogin=await freshContext.newPage();await relogin.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await relogin.getByLabel('כתובת אימייל').fill(email);await relogin.getByLabel('סיסמה').fill(password);await relogin.getByRole('button',{name:'התחברות',exact:true}).click();await relogin.waitForURL(/\/panel$/,{timeout:15000});await relogin.waitForTimeout(900);await relogin.screenshot({path:'test-results/root-beauty-relogin-mobile.png',fullPage:true});

const publicContext=await browser.newContext({viewport:{width:390,height:844}});const publicPage=await publicContext.newPage();await publicPage.goto(`http://127.0.0.1:3188/${slug}`,{waitUntil:'networkidle'});await publicPage.waitForTimeout(1000);await publicPage.getByRole('button',{name:'Root Facial',exact:true}).click();await publicPage.getByLabel('תאריך').fill('2026-12-26');await publicPage.waitForTimeout(1200);const slot=publicPage.locator('fieldset[aria-label="שעה"]').getByRole('button').first();await slot.waitFor({state:'visible',timeout:30000});await slot.click();await publicPage.getByLabel('שם מלא').fill('ROOT BEAUTY CUSTOMER');await publicPage.getByLabel('טלפון נייד').fill('0501234599');await publicPage.getByRole('button',{name:'קביעת תור',exact:true}).click();await publicPage.waitForTimeout(1500);await publicPage.screenshot({path:'test-results/root-beauty-public-booking-mobile.png',fullPage:true});

console.log(JSON.stringify({email,slug,credentialPath,ownerUrl:'http://127.0.0.1:3188/panel',publicUrl:`http://127.0.0.1:3188/${slug}`,body:(await relogin.locator('body').innerText()).slice(0,500),bookingBody:(await publicPage.locator('body').innerText()).slice(0,800)},null,2));
await freshContext.close();await publicContext.close();await browser.close();
