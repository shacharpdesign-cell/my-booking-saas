import fs from 'node:fs';
import { chromium } from '@playwright/test';

const stamp=Date.now().toString(36).slice(-6);
const browser=await chromium.launch({headless:true});
const results=[];
for(const [businessType,label,templateName] of [['barber','BARBER','TERRA'],['beauty','BEAUTY','LUXURY']]){
 const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();const exceptions=[];page.on('pageerror',error=>exceptions.push(error.message));
 await page.goto('http://127.0.0.1:3188/',{waitUntil:'networkidle'});
 await page.getByRole('button',{name:'פתיחת עסק חדש',exact:true}).click();
 await page.getByRole('button',{name:businessType==='barber'?'מספרה / ברבר':'יופי וקוסמטיקה',exact:true}).click();
 await page.getByLabel('שם העסק').fill(`${label} Wizard ${stamp}`);
 await page.getByLabel('טלפון העסק').fill('0500000000');
 await page.getByLabel('כתובת',{exact:true}).fill(`${label} 10, Tel Aviv`);
 await page.getByLabel(/כתובת לעמוד העסק/).fill(`${businessType}-wizard-${stamp}`);
 await page.getByLabel('אימייל').fill(`${businessType}-wizard-${stamp}@example.test`);
 await page.getByLabel('סיסמה').fill(`Wizard!${stamp}2026`);
 await page.screenshot({path:`test-results/wizard-${businessType}-step1-mobile.png`,fullPage:true});
 await page.getByRole('button',{name:'המשך לשירותים',exact:true}).click();
 await page.waitForTimeout(300);
 await page.screenshot({path:`test-results/wizard-${businessType}-step2-mobile.png`,fullPage:true});
 await page.getByRole('button',{name:'המשך לעיצוב',exact:true}).click();
 await page.waitForTimeout(300);
 await page.getByRole('button',{name:new RegExp(templateName)}).first().click({force:true});
 await page.screenshot({path:`test-results/wizard-${businessType}-step3-mobile.png`,fullPage:true});
 await page.getByRole('button',{name:'השלמת פתיחת העסק',exact:true}).click();
 await page.waitForTimeout(3500);
 await page.screenshot({path:`test-results/wizard-${businessType}-completion-mobile.png`,fullPage:true});
 const body=await page.locator('body').innerText();
 results.push({businessType,slug:`${businessType}-wizard-${stamp}`,exceptions,completion:body.includes('העסק שלך מוכן!'),body:body.slice(-1200)});
 await context.close();
}
console.log(JSON.stringify(results,null,2));await browser.close();
