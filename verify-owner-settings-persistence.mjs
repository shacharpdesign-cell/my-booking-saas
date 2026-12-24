import fs from 'node:fs';
import { chromium } from '@playwright/test';

const c=Object.fromEntries(fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8').trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const b=await chromium.launch({headless:true});const ctx=await b.newContext({viewport:{width:390,height:844}});const p=await ctx.newPage();const exceptions=[];p.on('pageerror',e=>exceptions.push(e.message));
await p.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await p.locator('input[type="email"]').fill(c.Email);await p.locator('input[type="password"]').fill(c.Password);await p.getByRole('button',{name:'התחברות',exact:true}).click();await p.waitForURL(/\/panel$/,{timeout:15000});await p.waitForTimeout(700);
await p.evaluate(()=>{[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='עוד')?.click()});await p.waitForTimeout(300);await p.evaluate(()=>{[...document.querySelectorAll('button')].find(x=>x.innerText.includes('העסק שלי'))?.click()});await p.waitForTimeout(900);
const sundayStart=p.getByLabel('ראשון: שעת פתיחה').first();if(await sundayStart.count()){await sundayStart.fill('09:30');await p.getByRole('button',{name:'שמור שעות פעילות',exact:true}).click().catch(()=>{});await p.waitForTimeout(1000)}
const lead=p.getByLabel('זמן התראה מינימלי להזמנת תור');if(await lead.count())await lead.fill('125');
const buffer=p.getByLabel('זמן הפסקה בין תורים');if(await buffer.count())await buffer.fill('17');
await p.getByRole('button',{name:'שמירת מדיניות ההזמנה',exact:true}).click().catch(()=>{});await p.waitForTimeout(1000);
const cancellationInput=p.locator('input[type="number"][min="0"][max="720"]');if(await cancellationInput.count())await cancellationInput.first().fill('36');
await p.getByRole('button',{name:'שמירת מדיניות',exact:true}).click().catch(()=>{});await p.waitForTimeout(1000);
await p.screenshot({path:'test-results/owner-settings-persistence-before-logout.png',fullPage:true});
await p.evaluate(()=>{localStorage.clear();sessionStorage.clear();});await p.goto('http://127.0.0.1:3188/',{waitUntil:'domcontentloaded'});await p.waitForTimeout(2500);
await p.locator('input[type="email"]').fill(c.Email);await p.locator('input[type="password"]').fill(c.Password);await p.getByRole('button',{name:'התחברות',exact:true}).click();await p.waitForURL(/\/panel$/,{timeout:15000});await p.waitForTimeout(700);await p.evaluate(()=>{[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='עוד')?.click()});await p.waitForTimeout(300);await p.evaluate(()=>{[...document.querySelectorAll('button')].find(x=>x.innerText.includes('העסק שלי'))?.click()});await p.waitForTimeout(900);
const result={exceptions,lead:await p.getByLabel('זמן התראה מינימלי להזמנת תור').inputValue().catch(()=>''),buffer:await p.getByLabel('זמן הפסקה בין תורים').inputValue().catch(()=>''),cancellation:await p.locator('input[type="number"][min="0"][max="720"]').first().inputValue().catch(()=>''),sundayStart:await p.getByLabel('ראשון: שעת פתיחה').first().inputValue().catch(()=>''),body:(await p.locator('body').innerText()).slice(-800)};console.log(JSON.stringify(result,null,2));await p.screenshot({path:'test-results/owner-settings-persistence-after-relogin.png',fullPage:true});await b.close();
