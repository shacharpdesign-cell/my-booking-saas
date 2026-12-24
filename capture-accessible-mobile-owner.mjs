import fs from 'node:fs';
import { chromium } from '@playwright/test';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const c=Object.fromEntries(text.trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:390,height:844}});
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await page.getByLabel('כתובת אימייל').fill(c.Email);
await page.getByLabel('סיסמה').fill(c.Password);
await page.getByRole('button',{name:'התחברות',exact:true}).click();
await page.waitForURL(/\/panel$/,{timeout:15000});
await page.waitForTimeout(1200);
for(const [label,file] of [['בית','home'],['יומן','calendar'],['לקוחות','customers']]){
  const button=page.locator('nav[aria-label="ניווט תחתון"]').getByRole('button',{name:label,exact:true});
  await button.waitFor({state:'visible',timeout:10000});
  await button.click();
  await page.waitForTimeout(900);
  await page.screenshot({path:`test-results/accessible-mobile-real-${file}.png`,fullPage:true});
}
console.log(JSON.stringify({ownerUrl:'http://127.0.0.1:3188/panel',authenticated:true,sections:['Home','Calendar','Customers']},null,2));
await browser.close();
