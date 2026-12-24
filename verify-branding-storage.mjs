import fs from 'node:fs';
import { chromium } from '@playwright/test';

const credentials=Object.fromEntries(fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8').trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const browser=await chromium.launch({headless:true});const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await page.getByLabel('כתובת אימייל').fill(credentials.Email);await page.getByLabel('סיסמה').fill(credentials.Password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});await page.waitForTimeout(1000);
await page.evaluate(()=>{[...document.querySelectorAll('button')].find(item=>item.innerText.trim()==='עוד')?.click();});await page.waitForTimeout(300);await page.evaluate(()=>{[...document.querySelectorAll('button')].find(item=>item.innerText.includes('העסק שלי'))?.click();});await page.waitForTimeout(700);
const base64=await page.evaluate(()=>new Promise(resolve=>{const canvas=document.createElement('canvas');canvas.width=120;canvas.height=120;const ctx=canvas.getContext('2d');ctx.fillStyle='#b85d3b';ctx.fillRect(0,0,120,120);canvas.toBlob(blob=>blob.arrayBuffer().then(buffer=>resolve(Buffer.from(buffer).toString('base64'))),'image/webp',0.8)}));
const buffer=Buffer.from(base64,'base64');
const logoInput=page.locator('input[type=file]').first();await logoInput.setInputFiles({name:'logo.webp',mimeType:'image/webp',buffer});await page.waitForTimeout(2500);
const session=await page.evaluate(()=>{const key=Object.keys(localStorage).find(key=>key.startsWith('sb-'));if(!key)return null;try{return JSON.parse(localStorage[key]).access_token||null}catch{return null}});
const usage=await page.evaluate(async token=>{const result=await fetch('/api/branding-images',{headers:{Authorization:`Bearer ${token}`}});return {status:result.status,body:await result.json()}},session);
console.log(JSON.stringify({usage,body:(await page.locator('body').innerText()).slice(-1500)},null,2));
await page.screenshot({path:'test-results/branding-storage-mobile-after.png',fullPage:true});await browser.close();
