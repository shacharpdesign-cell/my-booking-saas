import { chromium } from '@playwright/test';
import { execFileSync } from 'node:child_process';

function setTemplate(template, slug) {
  execFileSync('docker',['exec','supabase_db_booking-fullstack-isolated','psql','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-c',`UPDATE public.appearance_settings SET template_id='${template}',draft_template_id='${template}',published_at=clock_timestamp() WHERE profile_id=(SELECT id FROM public.profiles WHERE slug='${slug}');`],{stdio:'ignore'});
}

const browser=await chromium.launch({headless:true});
const cases=[
 ['TERRA','local-e2e-4e2ddc5a1309','Fresh Smart Beard','0500000001'],
 ['NOIR','local-e2e-4e2ddc5a1309','Fresh Smart Beard','0500000002'],
 ['LAVENDER','local-e2e-4e2ddc5a1309','Fresh Smart Beard','0500000003'],
 ['LUXURY','beauty-sprint-20261224','Classic Facial','0500000000'],
 ['SOFT','beauty-sprint-20261224','Classic Facial','0520000000'],
 ['NATURAL','beauty-sprint-20261224','Classic Facial','0530000000'],
];
const results=[];
for(const [template,slug,serviceName,phone] of cases){
 setTemplate(template.toLowerCase(),slug);
 const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();const captures=[];
 page.on('response',async response=>{if(response.url().includes('/api/bookings'))captures.push({status:response.status(),body:await response.text().catch(()=>'')})});
 await page.goto(`http://127.0.0.1:3188/${slug}`,{waitUntil:'networkidle'});await page.waitForTimeout(500);
 await page.getByRole('button').filter({hasText:serviceName}).first().click();
 await page.getByRole('button',{name:'התור הקרוב ביותר',exact:true}).click().catch(()=>{});
 await page.waitForTimeout(1800);
 let slotButton=page.getByRole('button',{name:/^\d{2}:\d{2}$/}).first();
 try{await slotButton.waitFor({state:'visible',timeout:15000})}catch{}
 if(await slotButton.count())await slotButton.click();
 await page.getByLabel('שם מלא').fill(`TEMPLATE ${template} GENUINE`).catch(()=>{});
 await page.getByLabel('טלפון נייד').fill(phone).catch(()=>{});
 await page.getByRole('button',{name:'קביעת תור',exact:true}).click().catch(()=>{});await page.waitForTimeout(2500);
 await page.screenshot({path:`test-results/public-template-${template.toLowerCase()}-booking-mobile.png`,fullPage:true});
 const body=await page.locator('body').innerText();
 results.push({template,slug,captures,confirmation:body.includes('התור נקבע בהצלחה'),body:(body).slice(-1200)});
 await context.close();
}
console.log(JSON.stringify(results,null,2));await browser.close();
