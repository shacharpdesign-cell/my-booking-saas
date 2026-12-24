import fs from 'node:fs';
import { chromium } from '@playwright/test';

const credentialText=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const credentials=Object.fromEntries(credentialText.trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:390,height:844}});
await page.goto('http://127.0.0.1:3211/',{waitUntil:'networkidle'});
await page.getByLabel('כתובת אימייל').fill(credentials.Email);
await page.getByLabel('סיסמה').fill(credentials.Password);
await page.getByRole('button',{name:'התחברות',exact:true}).click();
await page.waitForURL(/\/panel$/,{timeout:15000});
await page.waitForTimeout(1200);
await page.keyboard.press('Escape');

for(const [label,file] of [['בית','home'],['יומן','calendar'],['לקוחות','customers'],['התראות','notifications'],['עוד','more']]){
  const nav=page.locator('nav[aria-label="ניווט תחתון"]');
  const button=nav.getByRole('button',{name:label,exact:true});
  await button.waitFor({state:'visible',timeout:10000});
  await page.keyboard.press('Escape');
  await button.click();
  await page.waitForTimeout(900);
  await page.screenshot({path:`test-results/beauty-mobile-real-${file}.png`,fullPage:true});
}

const beauty=await browser.newPage({viewport:{width:390,height:844}});
await beauty.goto('http://127.0.0.1:3211/beauty-local-sprint',{waitUntil:'networkidle'});
await beauty.waitForTimeout(1500);
await beauty.screenshot({path:'test-results/beauty-public-real-mobile.png',fullPage:true});

console.log(JSON.stringify({ownerUrl:'http://127.0.0.1:3211/panel',beautyPublicUrl:'http://127.0.0.1:3211/beauty-local-sprint',authenticated:true,beautyOwnerLogin:false},null,2));
await browser.close();
