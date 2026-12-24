import fs from 'node:fs';
import { chromium } from '@playwright/test';

function creds(path) {
  return Object.fromEntries(fs.readFileSync(path,'utf8').trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
}

const browser=await chromium.launch({headless:true});
const results=[];
for(const [label,path,templateName] of [
  ['BARBER','C:\\secure-release\\isolated-smart-fill-owner.txt','NOIR'],
  ['BEAUTY','C:\\secure-release\\isolated-beauty-sprint-20261224-owner.txt','SOFT'],
]) {
  const c=creds(path); const context=await browser.newContext({viewport:{width:390,height:844}}); const page=await context.newPage(); const exceptions=[];
  page.on('pageerror',error=>exceptions.push(error.message));
  await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
  await page.getByLabel('כתובת אימייל').fill(c.Email); await page.getByLabel('סיסמה').fill(c.Password); await page.getByRole('button',{name:'התחברות',exact:true}).click(); await page.waitForURL(/\/panel$/,{timeout:15000}); await page.waitForTimeout(1200);
  await page.evaluate(()=>{const button=[...document.querySelectorAll('button')].find(item=>item.innerText.trim()==='עוד');button?.click();}); await page.waitForTimeout(300);
  await page.evaluate(()=>{const button=[...document.querySelectorAll('button')].find(item=>item.innerText.includes('העסק שלי'));button?.click();}); await page.waitForTimeout(700);
  await page.screenshot({path:`test-results/onboarding-${label.toLowerCase()}-before.png`,fullPage:true});
  const businessName=page.getByLabel('שם העסק');
  if(await businessName.count()) { await businessName.fill(label==='BARBER'?'Local E2E owner 4e2ddc5a1309':'BEAUTY Sprint 20261224'); }
  const template=page.getByRole('button',{name:new RegExp(templateName)}).first();
  if(await template.count()) await template.click({force:true});
  const instagram=page.getByPlaceholder('https://instagram.com/…'); if(await instagram.count()) await instagram.fill('https://instagram.com/mybooking_test');
  const facebook=page.getByPlaceholder('https://facebook.com/…'); if(await facebook.count()) await facebook.fill('https://facebook.com/mybooking.test');
  await page.getByRole('button',{name:'פרסום תבנית',exact:true}).click({force:true}).catch(()=>{}); await page.waitForTimeout(1200);
  await page.screenshot({path:`test-results/onboarding-${label.toLowerCase()}-after.png`,fullPage:true});
  const body=await page.locator('body').innerText();
  results.push({label,url:page.url(),exceptions,templateVisible:body.includes(templateName),instagramVisible:body.includes('Instagram')||body.includes('instagram'),socialSaved:body.includes('התבנית פורסמה')});
  await context.close();
}
console.log(JSON.stringify(results,null,2)); await browser.close();
