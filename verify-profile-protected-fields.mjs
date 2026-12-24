import fs from 'node:fs';
import { chromium } from '@playwright/test';
const credentials=Object.fromEntries(fs.readFileSync('C:\\secure-release\\isolated-beauty-sprint-20261224-owner.txt','utf8').trim().split(/\r?\n/).map(line=>{const i=line.indexOf('=');return[line.slice(0,i),line.slice(i+1)]}));
const browser=await chromium.launch({headless:true});const context=await browser.newContext();const page=await context.newPage();
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});await page.getByLabel('כתובת אימייל').fill(credentials.Email);await page.getByLabel('סיסמה').fill(credentials.Password);await page.getByRole('button',{name:'התחברות',exact:true}).click();await page.waitForURL(/\/panel$/,{timeout:15000});
const result=await page.evaluate(async()=>{
 const key=Object.keys(localStorage).find(item=>item.startsWith('sb-'));if(!key)return {error:'missing-session'};let token='';try{token=JSON.parse(localStorage[key]).access_token||''}catch{}
 if(!token)return {error:'missing-token'};
 const url='http://127.0.0.1:55421/rest/v1/profiles?id=eq.eec0c53d-c358-4394-b074-958716782b01';
 const outputs=[];
 for(const payload of [{slug:'attacker-slug'},{business_status:'inactive'},{business_type:'barber'},{weekly_hours:{}}]){
  const response=await fetch(url,{method:'PATCH',headers:{apikey:'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',Authorization:`Bearer ${token}`,'content-type':'application/json','Prefer':'return=minimal'},body:JSON.stringify(payload)});
  outputs.push({field:Object.keys(payload)[0],status:response.status,body:await response.text().catch(()=>'')});
 }
 return outputs;
});
console.log(JSON.stringify(result,null,2));await browser.close();
