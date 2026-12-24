import { chromium } from '@playwright/test';
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:390,height:844}});
await page.goto('http://127.0.0.1:3188/beauty-local-sprint',{waitUntil:'networkidle'});
await page.waitForTimeout(1500);
await page.screenshot({path:'test-results/beauty-public-auth-independent-mobile.png',fullPage:true});
console.log(JSON.stringify({url:page.url(),title:await page.title()},null,2));
await browser.close();
