import fs from 'node:fs';
const credentials=Object.fromEntries(fs.readFileSync('C:\\secure-release\\isolated-beauty-browser-owner.txt','utf8').trim().split(/\r?\n/).map(l=>{const i=l.indexOf('=');return[l.slice(0,i),l.slice(i+1)]}));
const login=await fetch('http://127.0.0.1:3188/api/auth/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email:credentials.Email,password:credentials.Password})});
const session=await login.json();
import { chromium } from '@playwright/test';
const browser=await chromium.launch({headless:true});
const page=await browser.newPage();
await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
const result=await page.evaluate(async token=>{
  try{
    const response=await fetch('http://127.0.0.1:55421/auth/v1/user',{headers:{Authorization:`Bearer ${token}`}});
    return {status:response.status,body:(await response.text()).slice(0,500)};
  }catch(error){return {status:'BROWSER_FETCH_ERROR',message:error instanceof Error?error.message:String(error)}}
},session.accessToken);
console.log(JSON.stringify(result,null,2));
await browser.close();
