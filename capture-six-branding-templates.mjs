import fs from 'node:fs';
import { chromium } from '@playwright/test';

function creds(path){return Object.fromEntries(fs.readFileSync(path,'utf8').trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return [line.slice(0,i),line.slice(i+1)];}));}
const browser=await chromium.launch({headless:true});
for(const [label,path,names] of [
 ['BARBER','C:\\secure-release\\isolated-smart-fill-owner.txt',['TERRA','NOIR','LAVENDER']],
 ['BEAUTY','C:\\secure-release\\isolated-beauty-sprint-20261224-owner.txt',['LUXURY','SOFT','NATURAL']],
]){
 const c=creds(path);const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();
 await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await page.getByLabel('כתובת אימייל').fill(c.Email);await page.getByLabel('סיסמה').fill(c.Password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});await page.waitForTimeout(700);
 await page.evaluate(()=>{[...document.querySelectorAll('button')].find(item=>item.innerText.trim()==='עוד')?.click()});await page.waitForTimeout(250);await page.evaluate(()=>{[...document.querySelectorAll('button')].find(item=>item.innerText.includes('העסק שלי'))?.click()});await page.waitForTimeout(700);
 for(const name of names){const button=page.getByRole('button',{name:new RegExp(name)}).first();if(await button.count()){await button.click({force:true});await page.waitForTimeout(300);await page.screenshot({path:`test-results/template-${name.toLowerCase()}.png`,fullPage:true});}}
 await context.close();
}
await browser.close();
