'use client';

import { useEffect, useState } from 'react';
import { getSupabase } from '../../lib/supabase';

type WaitlistRow = {
  request_id: string;
  customer_name: string;
  preferred_dates: string[];
  preferred_start: string | null;
  preferred_end: string | null;
  communication_preference: string;
  status: string;
  offer_consent: boolean;
};

type Readiness = {
  status: 'incomplete' | 'configured' | 'live_candidate';
  live_customer_ready: boolean;
  required_issues: Array<{code:string,label:string}>;
  optional_issues: Array<{code:string,label:string}>;
};

export default function WaitlistAndReadiness({ onNavigate }: { onNavigate:(view:string)=>void }) {
  const [rows,setRows]=useState<WaitlistRow[]>([]);
  const [readiness,setReadiness]=useState<Readiness|null>(null);
  const [filter,setFilter]=useState('');
  const [loading,setLoading]=useState(true);
  const [error,setError]=useState('');

  useEffect(()=>{let active=true;void(async()=>{const supabase=getSupabase();let waitlistLoaded=false;try{const waitlist=await supabase.rpc('owner_waitlist_list',{p_status:filter||null,p_limit:100});if(waitlist.error)throw waitlist.error;if(active){setRows((waitlist.data||[]) as WaitlistRow[]);waitlistLoaded=true}}catch{if(active)setError('לא ניתן לטעון רשימת המתנה כרגע.')}try{const assessment=await supabase.rpc('owner_assess_business_readiness');if(!assessment.error&&active)setReadiness((assessment.data?.[0]||null) as Readiness|null)}catch{}finally{if(active&&waitlistLoaded)setLoading(false);else if(active)setLoading(false)}})();return()=>{active=false}},[filter]);

  if(loading)return <p role="status" className="rounded-2xl border border-[#eadbd2] bg-white p-5 text-sm text-[#806d70]">טוען מצב המתנה ומוכנות...</p>;
  if(error)return <p role="alert" className="rounded-2xl border border-[#e7c8c3] bg-[#fff5f2] p-5 text-sm text-[#843e47]">{error}</p>;

  const required=Array.isArray(readiness?.required_issues)?readiness.required_issues as Array<Record<string,string>>:[];
  const optional=Array.isArray(readiness?.optional_issues)?readiness.optional_issues as Array<Record<string,string>>:[];

  return <section className="space-y-5" dir="rtl" aria-labelledby="waitlist-heading">
    <header><p className="text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">המתנה וצמיחה</p><h2 id="waitlist-heading" className="mt-1 text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">רשימת המתנה ומוכנות העסק</h2></header>
    <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><div className="flex flex-wrap items-center justify-between gap-3"><div><p className="text-xs font-bold text-[#987a64]">מוכנות עסקית</p><h3 className="mt-1 text-lg font-bold text-[#4c2031]">{readiness?.status==='configured'?'הגדרה בסיסית הושלמה':'הגדרה בסיסית אינה שלמה'}</h3></div><span className={`rounded-full px-3 py-1 text-[10px] font-bold ${readiness?.live_customer_ready?'bg-[#edf2e9] text-[#48634b]':'bg-[#f1ece9] text-[#806d70]'}`}>{readiness?.live_customer_ready?'מועמד להצגה ציבורית':'לא מוכן ללקוחות'}</span></div>{required.length>0&&<div className="mt-4 space-y-2">{required.map(issue=><button key={issue.code} type="button" onClick={()=>onNavigate('business')} className="flex min-h-11 w-full items-center justify-between rounded-xl border border-[#e7c8c3] bg-[#fff8f6] px-3 text-right text-xs font-semibold text-[#843e47]"><span>{issue.label}</span><span aria-hidden="true">←</span></button>)}</div>}{optional.length>0&&<p className="mt-4 text-xs leading-6 text-[#806d70]">שיפורים אופציונליים: {optional.map(issue=>issue.label).join(' · ')}</p>}<p className="mt-3 text-[11px] leading-5 text-[#806d70]">הסטטוס אינו מאשר הפעלה אמיתית ללקוחות, WhatsApp, תשלום או תפעול חיצוני.</p></section>

    <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><div className="flex flex-wrap items-end justify-between gap-3"><div><p className="text-xs font-bold text-[#987a64]">Waitlist</p><h3 className="mt-1 text-lg font-bold text-[#4c2031]">בקשות פעילות</h3></div><label className="grid gap-1 text-xs">מצב<select value={filter} onChange={event=>setFilter(event.target.value)} className="min-h-11 rounded-xl border border-[#dfcfc5] px-3"><option value="">כל הבקשות</option><option value="open">פתוחות</option><option value="offered">הוצעו הצעות</option><option value="accepted">אושרו</option><option value="expired">פג תוקף</option><option value="withdrawn">בוטלו</option></select></label></div>{rows.length===0?<p className="mt-4 rounded-xl border border-dashed border-[#d9c8bd] px-4 py-8 text-center text-sm text-[#806d70]">אין בקשות המתנה להצגה.</p>:<div className="mt-4 space-y-3">{rows.map(row=><article key={String(row.request_id)} className="rounded-xl border border-[#eadbd2] p-4"><div className="flex flex-wrap items-start justify-between gap-3"><div><p className="text-sm font-bold text-[#4c2031]">{String(row.customer_name||'לקוח/ה')}</p><p className="mt-1 text-xs text-[#806d70]">{String(row.communication_preference||'טלפון')} · {String(row.status||'open')}</p></div><span className="rounded-full bg-[#f4eee7] px-3 py-1 text-[10px] font-bold text-[#806d70]">{Array.isArray(row.preferred_dates)&&row.preferred_dates.length>0?`${row.preferred_dates.length} תאריכים מועדפים`:'גמיש'}</span></div>{row.preferred_start&&row.preferred_end&&<p className="mt-3 text-xs text-[#806d70]">טווח שעות: {String(row.preferred_start)}–{String(row.preferred_end)}</p>}<p className="mt-2 text-xs text-[#806d70]">הסכמה להצעות זמינות: {row.offer_consent?'אושרה':'לא אושרה'}</p></article>)}</div>}</section>
  </section>;
}
