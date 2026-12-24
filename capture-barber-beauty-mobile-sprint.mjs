import fs from 'node:fs';
import { chromium } from '@playwright/test';
const text=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const c=Object.fromEntries(text.trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:390,height:844}});
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await page.getByLabel('כתובת אימייל').fill(c.Email);await page.getByLabel('סיסמה').fill(c.Password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});await page.waitForTimeout(1200);
for(const [label,file] of [['בית','home'],['יומן','calendar'],['לקוחות','customers'],['התראות','notifications'],['עוד','more']]){
  const button=page.locator('nav[aria-label="ניווט תחתון"]').getByRole('button',{name:label,exact:true});
  if(await button.count()){await button.click({force:true});await page.waitForTimeout(900);await page.screenshot({path:`test-results/sprint-mobile-${file}.png`,fullPage:true});}
}
await page.setViewportSize({width:1440,height:900});await page.goto('http://127.0.0.1:3188/panel',{waitUntil:'networkidle'});await page.waitForTimeout(900);await page.screenshot({path:'test-results/sprint-desktop-owner.png',fullPage:true});
await page.goto('http://127.0.0.1:3188/beauty-local-sprint',{waitUntil:'networkidle'});await page.waitForTimeout(1200);await page.screenshot({path:'test-results/sprint-beauty-public-mobile.png',fullPage:true});
console.log(JSON.stringify({owner:'http://127.0.0.1:3188/panel',beautyPublic:'http://127.0.0.1:3188/beauty-local-sprint'},null,2));
await browser.close();
