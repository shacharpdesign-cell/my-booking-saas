import fs from 'node:fs';
import { chromium } from '@playwright/test';

const credentialText=fs.readFileSync('C:\\secure-release\\isolated-beauty-browser-owner.txt','utf8');
const credentials=Object.fromEntries(credentialText.trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const browser=await chromium.launch({headless:true});
const publicContext=await browser.newContext({viewport:{width:390,height:844}});
const publicPage=await publicContext.newPage();
await publicPage.goto('http://127.0.0.1:3188/beauty-browser-my1uwoxf',{waitUntil:'networkidle'});
await publicPage.waitForTimeout(1000);
await publicPage.getByRole('button').filter({hasText:'טיפול פנים לגמרי'}).first().click();
await publicPage.getByLabel('תאריך').fill('2026-12-25');
await publicPage.waitForTimeout(1500);
const firstSlot=publicPage.getByRole('button',{name:'09:00',exact:true});
await firstSlot.waitFor({state:'visible',timeout:30000});
await firstSlot.click();
await publicPage.getByLabel('שם מלא').fill('REAL BEAUTY AVAILABILITY CUSTOMER');
await publicPage.getByLabel('טלפון נייד').fill('0501234501');
await publicPage.getByRole('button',{name:'קביעת תור',exact:true}).click();
await publicPage.waitForTimeout(1800);
await publicPage.screenshot({path:'test-results/beauty-real-public-booking-mobile.png',fullPage:true});

const ownerContext=await browser.newContext({viewport:{width:390,height:844}});
const owner=await ownerContext.newPage();
await owner.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
await owner.getByLabel('כתובת אימייל').fill(credentials.Email);await owner.getByLabel('סיסמה').fill(credentials.Password);await owner.getByRole('button',{name:'התחברות',exact:true}).click();await owner.waitForURL(/\/panel$/,{timeout:15000});await owner.waitForTimeout(1500);
await owner.getByRole('button',{name:'יומן',exact:true}).click().catch(()=>{});await owner.waitForTimeout(700);await owner.screenshot({path:'test-results/beauty-real-owner-calendar-mobile.png',fullPage:true});

await owner.getByRole('button',{name:'חשבון והגדרות'}).click();await owner.getByRole('button',{name:'התנתקות'}).click();await owner.waitForURL(/\/$/,{timeout:15000});
const reloginContext=await browser.newContext({viewport:{width:390,height:844}});const relogin=await reloginContext.newPage();await relogin.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await relogin.getByLabel('כתובת אימייל').fill(credentials.Email);await relogin.getByLabel('סיסמה').fill(credentials.Password);await relogin.getByRole('button',{name:'התחברות',exact:true}).click();await relogin.waitForURL(/\/panel$/,{timeout:15000});await relogin.waitForTimeout(900);await relogin.screenshot({path:'test-results/beauty-real-relogin-mobile.png',fullPage:true});

console.log(JSON.stringify({publicUrl:publicPage.url(),ownerUrl:owner.url(),reloginUrl:relogin.url(),publicBody:(await publicPage.locator('body').innerText()).slice(0,1200)},null,2));
await publicContext.close();await ownerContext.close();await reloginContext.close();await browser.close();
