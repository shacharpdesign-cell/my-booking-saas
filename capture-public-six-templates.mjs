import { chromium } from '@playwright/test';
import { execFileSync } from 'node:child_process';
const browser=await chromium.launch({headless:true});
for(const [template,slug] of [
 ['terra','local-e2e-4e2ddc5a1309'],['noir','local-e2e-4e2ddc5a1309'],['lavender','local-e2e-4e2ddc5a1309'],
 ['luxury','beauty-sprint-20261224'],['soft','beauty-sprint-20261224'],['natural','beauty-sprint-20261224'],
]){
 execFileSync('docker',['exec','supabase_db_booking-fullstack-isolated','psql','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-c',`UPDATE public.appearance_settings SET template_id='${template}',draft_template_id='${template}',published_at=clock_timestamp() WHERE profile_id=(SELECT id FROM public.profiles WHERE slug='${slug}');`],{stdio:'ignore'});
 const context=await browser.newContext({viewport:{width:390,height:844}});const page=await context.newPage();const exceptions=[];page.on('pageerror',error=>exceptions.push(error.message));
 await page.goto(`http://127.0.0.1:3188/${slug}`,{waitUntil:'networkidle'});await page.waitForTimeout(700);await page.screenshot({path:`test-results/public-template-${template}-mobile.png`,fullPage:true});
 console.log(JSON.stringify({template,slug,exceptions,body:(await page.locator('body').innerText()).slice(0,500)}));await context.close();
}
await browser.close();
