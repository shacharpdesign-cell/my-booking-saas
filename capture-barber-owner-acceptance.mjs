import fs from 'node:fs';
import { chromium } from '@playwright/test';

const credentialText=fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8');
const credentials=Object.fromEntries(credentialText.trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:1440,height:900}});
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await page.getByLabel('כתובת אימייל').fill(credentials.Email);
await page.getByLabel('סיסמה').fill(credentials.Password);
await page.getByRole('button',{name:'התחברות',exact:true}).click();
await page.waitForURL(/\/panel$/,{timeout:15000});
await page.waitForTimeout(2500);
await page.screenshot({path:'test-results/barber-owner-dashboard-desktop.png',fullPage:true});

const notificationButton=page.getByRole('button',{name:/התראות/}).first();
await notificationButton.click().catch(()=>{});
await page.waitForTimeout(1500);
await page.screenshot({path:'test-results/barber-owner-notifications-desktop.png',fullPage:true});

await page.getByRole('button',{name:/Smart Fill/}).first().click().catch(()=>{});
await page.waitForTimeout(1500);
await page.screenshot({path:'test-results/barber-owner-smart-fill-desktop.png',fullPage:true});

await page.setViewportSize({width:390,height:844});
await page.goto('http://127.0.0.1:3188/panel',{waitUntil:'networkidle'});
await page.waitForTimeout(1500);
await page.screenshot({path:'test-results/barber-owner-dashboard-mobile.png',fullPage:true});
await notificationButton.click().catch(()=>{});
await page.waitForTimeout(1000);
await page.screenshot({path:'test-results/barber-owner-notifications-mobile.png',fullPage:true});

console.log(JSON.stringify({url:page.url(),authenticated:true,desktop:['test-results/barber-owner-dashboard-desktop.png','test-results/barber-owner-notifications-desktop.png','test-results/barber-owner-smart-fill-desktop.png'],mobile:['test-results/barber-owner-dashboard-mobile.png','test-results/barber-owner-notifications-mobile.png']},null,2));
await browser.close();
