import { chromium } from '@playwright/test';
import { execFileSync } from 'node:child_process';

const browser=await chromium.launch({headless:true});
const results=[];
for(const [template,phone] of [['luxury','0500000000'],['soft','0520000000'],['natural','0530000000']]){
 execFileSync('docker',['exec','supabase_db_booking-fullstack-isolated','psql','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-c',`UPDATE public.appearance_settings SET template_id='${template}',draft_template_id='${template}',published_at=clock_timestamp() WHERE profile_id=(SELECT id FROM public.profiles WHERE slug='beauty-sprint-20261224');`],{stdio:'ignore'});
 const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();const captures=[];
 page.on('response',async response=>{if(response.url().includes('/api/bookings')){captures.push({status:response.status(),body:await response.text().catch(()=>'')});}});
 await page.goto('http://127.0.0.1:3188/beauty-sprint-20261224',{waitUntil:'networkidle'});
 await page.getByRole('button').filter({hasText:'Classic Facial'}).first().click();
 await page.getByRole('button',{name:'התור הקרוב ביותר',exact:true}).click();
 await page.waitForTimeout(2000);
 const slot=page.getByRole('button',{name:/^\d{2}:\d{2}$/}).first();await slot.waitFor({state:'visible',timeout:60000});await slot.click();
 await page.getByLabel('שם מלא').fill(`TEMPLATE ${template.toUpperCase()} GENUINE`);await page.getByLabel('טלפון נייד').fill(phone);
 await page.getByRole('button',{name:'קביעת תור',exact:true}).click();await page.waitForTimeout(2500);
 await page.screenshot({path:`test-results/public-template-${template}-booking-mobile.png`,fullPage:true});
 const body=await page.locator('body').innerText();results.push({template,captures,confirmation:body.includes('התור נקבע בהצלחה')});await context.close();
}
console.log(JSON.stringify(results,null,2));await browser.close();
