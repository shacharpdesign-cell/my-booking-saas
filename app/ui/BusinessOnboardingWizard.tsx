'use client';

import { useEffect, useMemo, useState, type FormEvent } from 'react';
import { getBrandTemplates } from '../../lib/brandTemplates.mjs';
import { sanitizeOnboardingDraft } from '../../lib/onboardingDraft.mjs';

export type WizardDraft = {
  businessType: 'barber' | 'beauty';
  businessName: string;
  phone: string;
  address: string;
  slug: string;
  services: Array<{ key:string; name:string; duration:number; price:number }>;
  workingDays: number[];
  startTime: string;
  endTime: string;
  templateId: string;
};

const DRAFT_KEY = 'mybooking-three-step-onboarding';

const SUGGESTED = {
  barber: [
    { key:'barber-cut', name:'תספורת ועיצוב', duration:45, price:180 },
    { key:'barber-style', name:'פן ועיצוב שיער', duration:45, price:220 },
  ],
  beauty: [
    { key:'beauty-facial', name:'ניקוי עמוק לפנים', duration:60, price:360 },
    { key:'beauty-consult', name:'ייעוץ עור אישי', duration:30, price:180 },
  ],
} as const;

function makeDraft(businessType: 'barber'|'beauty' = 'barber'): WizardDraft {
  return {
    businessType,
    businessName:'', phone:'', address:'', slug:'',
    services:SUGGESTED[businessType].map(service=>({...service})),
    workingDays:[0,1,2,3,4,5], startTime:'09:00', endTime:'18:00', templateId:'',
  };
}

export default function BusinessOnboardingWizard({ onSubmit, loading, message }: {
  onSubmit:(draft: WizardDraft,email:string,password:string)=>Promise<void>;
  loading:boolean;
  message:string;
}) {
  const [initialSaved]=useState(()=>{
    if(typeof window==='undefined') return {draft:makeDraft(),step:1};
    try { const parsed=JSON.parse(localStorage.getItem(DRAFT_KEY)||'null'); const sanitized=sanitizeOnboardingDraft(parsed?.draft); if(sanitized){const type: 'barber'|'beauty'=sanitized.businessType==='beauty'?'beauty':'barber';return {draft:{...makeDraft(type),...sanitized,businessType:type,slug:sanitized.slug},step:Number(parsed.step)||1};} } catch {}
    return {draft:makeDraft(),step:1};
  });
  const [step,setStep]=useState(initialSaved.step);
  const [email,setEmail]=useState('');
  const [password,setPassword]=useState('');
  const [draft,setDraft]=useState<WizardDraft>(initialSaved.draft);
  const templates=useMemo(()=>getBrandTemplates(draft.businessType),[draft.businessType]);

  useEffect(()=>{
    if(typeof window!=='undefined') localStorage.setItem(DRAFT_KEY,JSON.stringify({draft:sanitizeOnboardingDraft(draft),step}));
  },[draft,step]);

  function updateDraft<K extends keyof WizardDraft>(key:K,value:WizardDraft[K]) { setDraft(current=>({...current,[key]:value})); }
  function selectType(type:'barber'|'beauty') {
    setDraft(current=>({
      ...makeDraft(type),
      businessName:current.businessName,
      phone:current.phone,address:current.address,slug:current.slug,
    }));
  }

  const validPhone=/^(?:05\d{8}|\+9725\d{8})$/.test(draft.phone.replace(/[-\s]/g,''));
  const validDetails=Boolean(draft.businessName.trim()&&validPhone&&draft.address.trim()&&draft.slug&&email&&password.length>=6);
  const validServices=draft.services.every(service=>service.name.trim()&&Number.isInteger(service.duration)&&service.duration>0&&Number(service.price)>=0)&&draft.services.length>0&&draft.workingDays.length>0&&draft.startTime<draft.endTime;

  async function submit(event:FormEvent) {
    event.preventDefault();
    if(step===1){ if(validDetails)setStep(2); return; }
    if(step===2){ if(validServices)setStep(3); return; }
    await onSubmit(draft,email,password);
  }

  function back(){ setStep(current=>Math.max(1,current-1)); }

  return <form onSubmit={submit} className="space-y-5" dir="rtl">
    <div className="flex items-center gap-2" aria-label={`שלב ${step} מתוך 3`}>
      {[1,2,3].map(index=><div key={index} className="h-1.5 flex-1 rounded-full" style={{background:index<=step?'#5a2439':'#eadbd2'}} />)}
    </div>
    <div className="flex items-center justify-between text-xs text-[#806d70]"><span>שלב {step} מתוך 3</span><span>{step===1?'פרטי העסק':step===2?'שירותים וזמינות':'מיתוג ועיצוב'}</span></div>

    {step===1 && <section className="space-y-4">
      <div className="grid grid-cols-2 gap-2" aria-label="סוג העסק">
        {(['barber','beauty'] as const).map(type=><button key={type} type="button" aria-pressed={draft.businessType===type} onClick={()=>selectType(type)} className={`min-h-16 rounded-xl border px-3 text-sm font-bold ${draft.businessType===type?'border-[#5a2439] bg-[#5a2439] text-white':'border-[#eadbd2] bg-white text-[#60424e]'}`}>{type==='barber'?'מספרה / ברבר':'יופי וקוסמטיקה'}</button>)}
      </div>
      <label className="block text-xs font-semibold">שם העסק<input required value={draft.businessName} onChange={event=>updateDraft('businessName',event.target.value)} maxLength={120} autoComplete="organization" className="mt-1.5 min-h-12 w-full rounded-xl border border-[#dfcfc5] px-3 text-sm" /></label>
      <label className="block text-xs font-semibold">טלפון העסק<input required dir="ltr" value={draft.phone} onChange={event=>updateDraft('phone',event.target.value)} placeholder="050-0000000" className="mt-1.5 min-h-12 w-full rounded-xl border border-[#dfcfc5] px-3 text-left text-sm" /></label>
      <label className="block text-xs font-semibold">כתובת<input required value={draft.address} onChange={event=>updateDraft('address',event.target.value)} autoComplete="street-address" className="mt-1.5 min-h-12 w-full rounded-xl border border-[#dfcfc5] px-3 text-sm" /></label>
      <label className="block text-xs font-semibold">כתובת לעמוד העסק<div dir="ltr" className="mt-1.5 flex items-center rounded-xl border border-[#dfcfc5] bg-white"><span className="px-3 text-xs text-[#806d70]">/</span><input required value={draft.slug} onChange={event=>updateDraft('slug',event.target.value.toLowerCase().replace(/[^a-z0-9-]/g,''))} maxLength={63} className="min-h-12 min-w-0 flex-1 px-1 text-left text-sm outline-none" placeholder="my-studio" /></div></label>
      <div className="grid gap-3 sm:grid-cols-2"><label className="block text-xs font-semibold">אימייל<input required type="email" value={email} onChange={event=>setEmail(event.target.value)} dir="ltr" autoComplete="email" className="mt-1.5 min-h-12 w-full rounded-xl border border-[#dfcfc5] px-3 text-left text-sm" /></label><label className="block text-xs font-semibold">סיסמה<input required type="password" value={password} onChange={event=>setPassword(event.target.value)} minLength={6} autoComplete="new-password" className="mt-1.5 min-h-12 w-full rounded-xl border border-[#dfcfc5] px-3 text-sm" /></label></div>
    </section>}

    {step===2 && <section className="space-y-4">
      <div className="space-y-2">{draft.services.map((service,index)=><div key={`${service.name}-${index}`} className="grid grid-cols-[minmax(0,1fr)_76px_82px] gap-2 rounded-xl border border-[#eadbd2] bg-white p-3"><label className="min-w-0 text-xs font-semibold">שירות<input value={service.name} onChange={event=>setDraft(current=>({...current,services:current.services.map((item,itemIndex)=>itemIndex===index?{...item,name:event.target.value}:item)}))} className="mt-1 block min-h-10 w-full rounded-lg border px-2 text-sm" /></label><label className="text-xs font-semibold">דקות<input type="number" min="5" step="5" value={service.duration} onChange={event=>setDraft(current=>({...current,services:current.services.map((item,itemIndex)=>itemIndex===index?{...item,duration:Number(event.target.value)}:item)}))} className="mt-1 block min-h-10 w-full rounded-lg border px-2 text-sm" /></label><label className="text-xs font-semibold">מחיר<input type="number" min="0" value={service.price} onChange={event=>setDraft(current=>({...current,services:current.services.map((item,itemIndex)=>itemIndex===index?{...item,price:Number(event.target.value)}:item)}))} className="mt-1 block min-h-10 w-full rounded-lg border px-2 text-sm" /></label></div>)}</div>
      <div><p className="mb-2 text-xs font-semibold">ימי פעילות</p><div className="grid grid-cols-4 gap-2">{['ראשון','שני','שלישי','רביעי','חמישי','שישי','שבת'].map((day,index)=><button key={day} type="button" aria-pressed={draft.workingDays.includes(index)} onClick={()=>updateDraft('workingDays',draft.workingDays.includes(index)?draft.workingDays.filter(dayIndex=>dayIndex!==index):[...draft.workingDays,index].sort())} className={`min-h-11 rounded-lg border text-xs font-bold ${draft.workingDays.includes(index)?'border-[#315145] bg-[#315145] text-white':'border-[#dfcfc5] bg-white text-[#60424e]'}`}>{day}</button>)}</div></div>
      <div className="grid grid-cols-2 gap-3"><label className="text-xs font-semibold">פתיחה<input type="time" value={draft.startTime} onChange={event=>updateDraft('startTime',event.target.value)} className="mt-1.5 min-h-12 w-full rounded-xl border px-3" /></label><label className="text-xs font-semibold">סגירה<input type="time" value={draft.endTime} onChange={event=>updateDraft('endTime',event.target.value)} className="mt-1.5 min-h-12 w-full rounded-xl border px-3" /></label></div>
    </section>}

    {step===3 && <section className="space-y-4">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">{templates.map(template=><button key={template.id} type="button" aria-pressed={draft.templateId===template.id||(draft.templateId===''&&template.id===templates[0].id)} onClick={()=>updateDraft('templateId',template.id)} className={`overflow-hidden rounded-xl border text-right ${draft.templateId===template.id||(draft.templateId===''&&template.id===templates[0].id)?'border-[#5a2439] ring-2 ring-[#5a2439]/15':'border-[#eadbd2]'}`}><div className="h-28 p-2" style={{background:template.colors.background}}><div className="h-full rounded-lg p-3 shadow-sm" style={{background:template.colors.surface,color:template.colors.ink,borderRadius:template.layout==='soft'?'18px':template.layout==='organic'?'12px':'4px'}}><span className="block text-[10px] font-bold">{draft.businessName||'שם העסק'}</span><span className="mt-3 block h-2 w-16 rounded-full" style={{background:template.colors.accent}} /><span className="mt-3 block h-10 rounded-md border opacity-60" style={{borderColor:template.colors.muted}} /></div></div><div className="p-3"><strong className="block text-sm">{template.name}</strong><span className="mt-1 block text-xs leading-5 text-[#806d70]">{template.description}</span></div></button>)}</div>
      <div className="rounded-xl border border-dashed border-[#d9c8bd] bg-[#faf6f2] p-4 text-xs leading-6 text-[#806d70]"><strong className="block text-[#4c2031]">לוגו וכיסוי - אופציונלי</strong>ניתן להעלות ולהחליף אותם בהגדרות העיצוב לאחר פתיחת העסק. השלמה אינה תלויה באחסון תמונות.</div>
    </section>}

    {message&&<p role="status" className="rounded-xl border border-[#e5d5cb] bg-[#fff7f2] p-3 text-sm text-[#843e47]">{message}</p>}
    <div className="flex gap-2"><button type="button" onClick={back} disabled={step===1} className="min-h-12 rounded-xl border border-[#d9c8bd] px-4 text-sm font-bold text-[#60424e] disabled:opacity-40">חזרה</button><button type="submit" disabled={loading||(step===1&&!validDetails)||(step===2&&!validServices)} className="min-h-12 flex-1 rounded-xl bg-[#5a2439] px-4 text-sm font-bold text-white disabled:opacity-50">{step===1?'המשך לשירותים':step===2?'המשך לעיצוב':'השלמת פתיחת העסק'}</button></div>
  </form>;
}
