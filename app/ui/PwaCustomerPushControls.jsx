'use client';

import { useState } from 'react';

function base64ToUint8Array(base64String) {
  const padding='='.repeat((4-(base64String.length%4))%4);
  const base64=(base64String+padding).replace(/-/g,'+').replace(/_/g,'/');
  const raw=atob(base64);
  return Uint8Array.from([...raw].map(character=>character.charCodeAt(0)));
}

export default function PwaCustomerPushControls({ managementToken, waitlistToken, compact=false }) {
  const [permission,setPermission]=useState(typeof Notification==='undefined'?'default':Notification.permission);
  const [busy,setBusy]=useState(false);
  const [enabled,setEnabled]=useState(false);
  const [message,setMessage]=useState('');
  const isIos=/iPhone|iPad|iPod/i.test(typeof navigator==='undefined'?'':navigator.userAgent);
  const isAndroid=/Android/i.test(typeof navigator==='undefined'?'':navigator.userAgent);

  async function activate(){
    setBusy(true);setMessage('');
    try{
      if(!('serviceWorker' in navigator)||!('PushManager' in window)||typeof Notification==='undefined')throw new Error('דפדפן זה אינו תומך בהתראות Push. ניתן להמשיך עם קישור הניהול ולהוספת אירוע ליומן.');
      const permissionResult=await Notification.requestPermission(); setPermission(permissionResult);
      if(permissionResult!=='granted')throw new Error('הרשאת ההתראות נדחתה. קישור הניהול והיומן נשארים חלופות בטוחות.');
      const keyResponse=await fetch('/api/push/vapid-public-key',{cache:'no-store'}); const keyResult=await keyResponse.json();
      if(!keyResponse.ok||!keyResult.configured||!keyResult.publicKey)throw new Error('התראות Push חיצוניות עדיין מושבתות. אפשר להמשיך בקישור הניהול.');
      const registration=await navigator.serviceWorker.ready;
      let subscription=await registration.pushManager.getSubscription();
      if(!subscription){subscription=await registration.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:base64ToUint8Array(keyResult.publicKey).buffer});}
      const response=await fetch('/api/customer-push/subscription',{method:'POST',headers:{'content-type':'application/json'},cache:'no-store',body:JSON.stringify({token:managementToken||undefined,waitlistToken:waitlistToken||undefined,subscription:subscription.toJSON(),deviceName:isIos?'iPhone/iPad':isAndroid?'Android':'Browser'})});
      const result=await response.json(); if(!response.ok)throw new Error(result.error||'לא ניתן להפעיל התראות.');
      setEnabled(true); setMessage('התראות המכשיר נשמרו. שליחה חיצונית יכולה להישאר מושבתת עד הפעלה מפורשת.');
    }catch(error){setMessage(error instanceof Error?error.message:'לא ניתן להפעיל התראות Push.');}finally{setBusy(false)}
  }

  async function revoke(){
    setBusy(true);setMessage('');
    try{
      const registration=await navigator.serviceWorker.ready; const subscription=await registration.pushManager.getSubscription();
      await fetch('/api/customer-push/subscription',{method:'DELETE',headers:{'content-type':'application/json'},cache:'no-store',body:JSON.stringify({token:managementToken,endpoint:subscription?.endpoint||''})});
      if(subscription)await subscription.unsubscribe(); setEnabled(false); setMessage('התראות המכשיר כובו.');
    }catch{setMessage('לא ניתן לכבות התראות כרגע.')}finally{setBusy(false)}
  }

  if(!managementToken&&!waitlistToken)return null;
  return (
    <section className={`${compact?'mt-3':'mt-5'} rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4`} aria-label="התראות לתור">
      <p className="text-xs font-bold text-[#4c2031]">התראות למכשיר, אופציונלי</p>
      <p className="mt-1 text-xs leading-5 text-[#806d70]">אפשר לבחור לקבל אישור, תזכורת או עדכון על שינוי או ביטול. ההפעלה אינה נדרשת לקביעת התור.</p>
      {isIos&&<p className="mt-2 text-[11px] leading-5 text-[#806d70]">iPhone/iPad: פתחו בספארי, הוסיפו למסך הבית, ולאחר מכן לחצו על הפעלה והעניקו הרשאה תחת הגדרות ההתראות.</p>}
      {isAndroid&&<p className="mt-2 text-[11px] leading-5 text-[#806d70]">Android: לחצו על הפעלה ואשרו את בקשת ההתראות בדפדפן; אם נדרשת, אפשרו התראות בהגדרות האתר של Chrome.</p>}
      {enabled?<button type="button" onClick={()=>void revoke()} disabled={busy} className="mt-3 min-h-11 w-full rounded-xl border border-[#d9c8bd] bg-white px-4 py-3 text-sm font-semibold text-[#603143]">כיבוי התראות במכשיר</button>:<button type="button" onClick={()=>void activate()} disabled={busy||permission==='denied'} className="mt-3 min-h-11 w-full rounded-xl bg-[#315145] px-4 py-3 text-sm font-semibold text-white disabled:opacity-50">הפעלת התראות לתור</button>}
      {permission==='denied'&&<p className="mt-2 text-[11px] text-[#843e47]">הרשאת ההתראות נדחתה או חסומה בדפדפן. ניתן להמשיך בקישור המאובטח ולהוסיף אירוע ליומן.</p>}
      {message&&<p role="status" className="mt-2 text-xs leading-5 text-[#48634b]">{message}</p>}
      {managementToken&&<a href={`/manage/#${managementToken}`} className="mt-3 block min-h-11 rounded-xl border border-[#d9c8bd] bg-white px-4 py-3 text-center text-sm font-semibold text-[#603143]">פתיחת קישור מאובטח לניהול התור</a>}
    </section>
  );
}
