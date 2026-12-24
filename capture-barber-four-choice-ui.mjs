import fs from 'node:fs';
import { chromium } from '@playwright/test';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const c=Object.fromEntries(text.trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:1440,height:900}});
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await page.getByLabel('כתובת אימייל').fill(c.Email); await page.getByLabel('סיסמה').fill(c.Password);
await page.getByRole('button',{name:'התחברות',exact:true}).click(); await page.waitForURL(/\/panel$/,{timeout:15000}); await page.waitForTimeout(2000);

for(let i=0;i<5;i++) await page.getByRole('button',{name:'יום הבא',exact:true}).click().catch(()=>{});
await page.waitForTimeout(1200); await page.screenshot({path:'test-results/barber-owner-lock-calendar-desktop.png',fullPage:true});

await page.getByRole('button',{name:'פתיחת מרכז ההתראות'}).click().catch(()=>{}); await page.waitForTimeout(1500);
const cancellationCards=page.locator('article').filter({hasText:'תור בוטל'});
const count=await cancellationCards.count();
const actions=[];
for(const label of ['נעילה אישית','פתוח להזמנה רגילה','מילוי ידני','מילוי אוטומטי']){
  const button=page.getByRole('button',{name:label,exact:true}).first();
  if(await button.count()){await button.click(); actions.push(label); await page.waitForTimeout(700);}
}
await page.screenshot({path:'test-results/barber-owner-four-choices-desktop.png',fullPage:true});

await page.setViewportSize({width:390,height:844}); await page.goto('http://127.0.0.1:3188/panel',{waitUntil:'networkidle'}); await page.waitForTimeout(1200);
await page.getByRole('button',{name:'פתיחת מרכז ההתראות'}).click().catch(()=>{}); await page.waitForTimeout(1200);
await page.screenshot({path:'test-results/barber-owner-four-choices-mobile.png',fullPage:true});
console.log(JSON.stringify({url:page.url(),authenticated:true,cancellationCards:count,actionsClicked:actions},null,2));
await browser.close();
