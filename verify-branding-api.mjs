import fs from 'node:fs';
import { chromium } from '@playwright/test';

const credentials=Object.fromEntries(fs.readFileSync('C:\\secure-release\\isolated-smart-fill-owner.txt','utf8').trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const browser=await chromium.launch({headless:true});const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await page.getByLabel('כתובת אימייל').fill(credentials.Email);await page.getByLabel('סיסמה').fill(credentials.Password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});await page.waitForTimeout(700);
const result=await page.evaluate(async()=>{
  const canvas=document.createElement('canvas');canvas.width=120;canvas.height=120;const ctx=canvas.getContext('2d');ctx.fillStyle='#b85d3b';ctx.fillRect(0,0,120,120);const blob=await new Promise(resolve=>canvas.toBlob(resolve,'image/webp',0.8));
  const keys=Object.keys(localStorage).filter(key=>key.startsWith('sb-'));let token=null;for(const key of keys){try{const value=JSON.parse(localStorage[key]);token=value.access_token||value.currentSession?.access_token||token}catch{}}
  if(!token)return {status:0,body:{error:'missing-token'}};
  const form=new FormData();form.set('kind','logo');form.set('replaceId','');form.set('file',blob,'logo.webp');
  const response=await fetch('/api/branding-images',{method:'POST',headers:{Authorization:`Bearer ${token}`},body:form});
  const body=await response.json();
  const usageResponse=await fetch('/api/branding-images',{headers:{Authorization:`Bearer ${token}`},cache:'no-store'});const usage=await usageResponse.json();
  return {status:response.status,body,usage};
});
console.log(JSON.stringify(result,null,2));await browser.close();
