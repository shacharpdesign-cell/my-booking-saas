import fs from 'node:fs';
import { chromium } from '@playwright/test';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const c=Object.fromEntries(text.trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:1440,height:900}});
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await page.getByLabel('כתובת אימייל').fill(c.Email);await page.getByLabel('סיסמה').fill(c.Password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});await page.waitForTimeout(1200);
for(const [width,height] of [[360,800],[390,844],[430,932],[768,1024],[1440,900]]){
  await page.setViewportSize({width,height});await page.goto('http://127.0.0.1:3188/panel',{waitUntil:'networkidle'});await page.waitForTimeout(700);
  await page.screenshot({path:`test-results/sprint-owner-${width}.png`,fullPage:false});
}
await page.setViewportSize({width:390,height:844});await page.goto('http://127.0.0.1:3188/local-e2e-4e2ddc5a1309',{waitUntil:'networkidle'});await page.waitForTimeout(1200);await page.screenshot({path:'test-results/sprint-public-booking-mobile.png',fullPage:true});
console.log(JSON.stringify({owner:'http://127.0.0.1:3188/panel',public:'http://127.0.0.1:3188/local-e2e-4e2ddc5a1309',widths:[360,390,430,768,1440]},null,2));
await browser.close();
