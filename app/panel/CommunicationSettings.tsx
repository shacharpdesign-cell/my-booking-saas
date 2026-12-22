'use client';

import { FormEvent, useEffect, useState } from 'react';
import { getSupabase } from '../../lib/supabase';
import { META_TEMPLATE_DRAFTS } from '../../lib/metaWhatsAppTemplates.mjs';
import PwaPushControls from '../ui/PwaPushControls';

export default function CommunicationSettings({ profileId }: { profileId:string }) {
  const [draft,setDraft] = useState<{
    confirmation_enabled:boolean; reminder_enabled:boolean; cancellation_enabled:boolean; reschedule_enabled:boolean;
    attendance_confirmation_enabled:boolean; attendance_reminder_hours:number; additional_reminder_hours:number|null;
    owner_enabled:boolean; quiet_hours_start:string; quiet_hours_end:string; manual_whatsapp_enabled:boolean;
  }>({
    confirmation_enabled:true, reminder_enabled:true, cancellation_enabled:true, reschedule_enabled:true,
    attendance_confirmation_enabled:true, attendance_reminder_hours:24, additional_reminder_hours:2,
    owner_enabled:true, quiet_hours_start:'', quiet_hours_end:'', manual_whatsapp_enabled:true,
  });
  const [saving,setSaving] = useState(false);
  const [connectionLoading,setConnectionLoading] = useState(true);
  const [connection,setConnection] = useState<{
    simulated?:boolean;
    status?:string;
    displayPhoneNumber?:string|null;
    phoneNumberId?:string|null;
    wabaId?:string|null;
    permissionStatus?:{verified?:boolean;mode?:string};
    lastVerifiedAt?:string|null;
    connectedAt?:string|null;
    disconnectedAt?:string|null;
    tokenExpiresAt?:string|null;
  }|null>(null);
  const [realDeliveryEnabled,setRealDeliveryEnabled] = useState(false);
  const [message,setMessage] = useState('');

  useEffect(()=>{
    let active=true;
    void getSupabase().from('notification_preferences').select('*').eq('profile_id',profileId).maybeSingle().then((result: { data: Record<string, unknown>|null; error: unknown })=>{
      const { data,error }=result;
      if (!active||error||!data) return;
      setDraft(current=>({...current,
        confirmation_enabled:typeof data.confirmation_enabled==='boolean'?data.confirmation_enabled:current.confirmation_enabled,
        reminder_enabled:typeof data.reminder_enabled==='boolean'?data.reminder_enabled:current.reminder_enabled,
        cancellation_enabled:typeof data.cancellation_enabled==='boolean'?data.cancellation_enabled:current.cancellation_enabled,
        reschedule_enabled:typeof data.reschedule_enabled==='boolean'?data.reschedule_enabled:current.reschedule_enabled,
        attendance_confirmation_enabled:typeof data.attendance_confirmation_enabled==='boolean'?data.attendance_confirmation_enabled:current.attendance_confirmation_enabled,
        attendance_reminder_hours:typeof data.attendance_reminder_hours==='number'?data.attendance_reminder_hours:current.attendance_reminder_hours,
        additional_reminder_hours:typeof data.additional_reminder_hours==='number'?data.additional_reminder_hours:current.additional_reminder_hours,
        owner_enabled:typeof data.owner_enabled==='boolean'?data.owner_enabled:current.owner_enabled,
        manual_whatsapp_enabled:typeof data.manual_whatsapp_enabled==='boolean'?data.manual_whatsapp_enabled:current.manual_whatsapp_enabled,
        quiet_hours_start:typeof data.quiet_hours_start==='string'?data.quiet_hours_start:'',
        quiet_hours_end:typeof data.quiet_hours_end==='string'?data.quiet_hours_end:'',
      }));
    });
    return ()=>{active=false};
  },[profileId]);

  useEffect(()=>{
    let active=true;
    void (async()=>{
      try{
        const {data}=await getSupabase().auth.getSession(); const token=data.session?.access_token;
        if(!token)return;
        const response=await fetch('/api/whatsapp/connection',{headers:{Authorization:`Bearer ${token}`},cache:'no-store'});
        const result=await response.json();
        if(active&&response.ok){setConnection(result.connection||null);setRealDeliveryEnabled(result.realDeliveryEnabled===true)}
      }catch{}
      finally{if(active)setConnectionLoading(false)}
    })();
    return ()=>{active=false};
  },[]);

  async function connectionAction(action:'simulate_connect'|'disconnect') {
    setConnectionLoading(true); setMessage('');
    try{
      const {data}=await getSupabase().auth.getSession(); const token=data.session?.access_token;
      if(!token)throw new Error('Authentication required');
      const response=await fetch('/api/whatsapp/connection',{method:'POST',headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'},body:JSON.stringify({action})});
      const result=await response.json();
      if(!response.ok)throw new Error(result.error||'WhatsApp connection action failed');
      setConnection(result.connection||null);
      setMessage(action==='disconnect'?'החיבור המקומי נותק.':'חיבור סימולציה הוכן לבדיקה מקומית בלבד. שליחה אמיתית נשארת מושבתת.');
    }catch(error){setMessage(error instanceof Error?error.message:'לא ניתן לעדכן את חיבור WhatsApp.')}finally{setConnectionLoading(false)}
  }

  async function save(event:FormEvent) {
    event.preventDefault(); setSaving(true); setMessage('');
    try {
      const payload={...draft,profile_id:profileId,updated_at:new Date().toISOString(),quiet_hours_start:draft.quiet_hours_start||null,quiet_hours_end:draft.quiet_hours_end||null};
      const {error}=await getSupabase().from('notification_preferences').upsert(payload,{onConflict:'profile_id'});
      if(error) throw error;
      setMessage('הגדרות התקשורת נשמרו. שליחה חיצונית עדיין מושבתת.');
    } catch { setMessage('המיגרציה או ההרשאות של הודעות התקשורת עדיין אינם זמינים.'); }
    finally { setSaving(false); }
  }

  const toggle = (key:keyof typeof draft)=><input type="checkbox" checked={Boolean(draft[key])} onChange={event=>setDraft(current=>({...current,[key]:event.target.checked}))} className="size-5 accent-[#5a2439]" />;

  return (
    <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5 sm:p-7" aria-labelledby="communication-settings-heading">
      <header><p className="text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">הודעות</p><h2 id="communication-settings-heading" className="mt-1 text-xl font-semibold text-[#4c2031]">הגדרות התראות ותקשורת</h2></header>
      <p className="mt-2 text-xs leading-6 text-[#806d70]">שליחה אוטומטית חיצונית אינה זמינה כרגע. אפשר להכין הודעות WhatsApp ידנית; לא נשלחת הודעה באופן אוטומטי.</p>

      <section data-testid="whatsapp-connection" className="mt-5 rounded-2xl border border-[#eadbd2] bg-[#faf6f2] p-4" aria-labelledby="whatsapp-connection-heading">
        <div className="flex flex-wrap items-start justify-between gap-3"><div><p className="text-[10px] font-bold text-[#987a64]">WhatsApp Cloud</p><h3 id="whatsapp-connection-heading" className="mt-1 text-sm font-bold text-[#4c2031]">חיבור עסקי</h3></div><span className={`rounded-full px-3 py-1 text-[10px] font-bold ${connection?.simulated?'bg-[#f3e8dc] text-[#815d3d]':realDeliveryEnabled?'bg-[#edf2e9] text-[#48634b]':'bg-[#f1ece9] text-[#806d70]'}`}>{connection?.simulated?'סימולציה מקומית':realDeliveryEnabled?'חיבור רשמי מוגדר':'ממתין להגדרה חיצונית'}</span></div>
        {connectionLoading?<p className="mt-3 text-xs text-[#806d70]">טוען מצב חיבור...</p>:<><p className="mt-3 text-xs leading-6 text-[#806d70]">{connection?.simulated?'חיבור בדמו בלבד. לא חובר חשבון Meta ולא נשלחות הודעות.':realDeliveryEnabled?'שירות רשמי מוגדר. יש להשלים אימות עסק, מספר ויכולת template לפני שליחה.':'האפשרות לחיבור Meta אינה מופעלת בסביבה זו.'}</p>{connection?.simulated?<button type="button" onClick={()=>void connectionAction('disconnect')} className="mt-3 min-h-11 rounded-xl border border-[#d9c8bd] px-4 text-xs font-bold text-[#603143]">ניתוק סימולציה</button>:<button type="button" onClick={()=>void connectionAction('simulate_connect')} className="mt-3 min-h-11 rounded-xl bg-[#315145] px-4 text-xs font-bold text-white">הכנת חיבור סימולציה מקומית</button>}<button type="button" disabled className="mt-2 mr-2 min-h-11 rounded-xl border border-[#e2d7d0] px-4 text-xs font-bold text-[#806d70] disabled:opacity-50">התחברות Meta Embedded Signup</button></>}
        <div className="mt-4 grid gap-2 sm:grid-cols-2"><div className="rounded-lg border border-[#eadbd2] bg-white p-3"><p className="text-[10px] text-[#987a64]">מספר עסק</p><p className="mt-1 text-sm font-bold text-[#4c2031]">{connection?.displayPhoneNumber||'לא מחובר'}</p></div><div className="rounded-lg border border-[#eadbd2] bg-white p-3"><p className="text-[10px] text-[#987a64]">סטטוס אימות</p><p className="mt-1 text-sm font-bold text-[#4c2031]">{connection?.simulated?'סימולציה בלבד':connection?.permissionStatus?.verified?'מאומת':'לא מאומת'}</p></div></div>
        <details className="mt-4 rounded-lg border border-[#eadbd2] bg-white p-3"><summary className="cursor-pointer text-xs font-bold text-[#603143]">תבניות הודעה מוגדרות</summary><div className="mt-3 space-y-2">{META_TEMPLATE_DRAFTS.map(template=><div key={template.eventType} className="rounded-lg border border-[#eadbd2] p-3"><p className="text-xs font-bold text-[#4c2031]">{template.name}</p><p className="mt-1 text-[11px] leading-5 text-[#806d70]">{template.contentPreview}</p><p className="mt-2 text-[10px] text-[#987a64]">{template.category} · טיוטה · לא אושרה על ידי Meta</p></div>)}</div></details>
      </section>
      <PwaPushControls profileId={profileId} />
      <form onSubmit={save} className="mt-5 space-y-3">
        {[
          ['confirmation_enabled','אישור הזמנה'],['attendance_confirmation_enabled','בקשת אישור נוכחות'],['reminder_enabled','תזכורות לתור'],
          ['cancellation_enabled','עדכון ביטול'],['reschedule_enabled','עדכון שינוי מועד'],['owner_enabled','התראות לבעל העסק'],['manual_whatsapp_enabled','הכנת WhatsApp ידנית'],
        ].map(([key,label])=><label key={String(key)} className="flex min-h-12 items-center justify-between gap-3 rounded-xl border border-[#eadbd2] px-4 py-3 text-sm font-semibold text-[#60424e]"><span>{String(label)}</span>{toggle(key as keyof typeof draft)}</label>)}

        <div className="grid gap-3 sm:grid-cols-2">
          <label className="grid gap-1 text-xs font-semibold">תזכורת ראשונה לפני התור (שעות)<input type="number" min="1" max="720" value={draft.attendance_reminder_hours} onChange={event=>setDraft(current=>({...current,attendance_reminder_hours:Number(event.target.value)||24}))} className="min-h-11 rounded-xl border px-3" /></label>
          <label className="grid gap-1 text-xs font-semibold">תזכורת נוספת לפני התור (שעות)<input type="number" min="0" max="720" value={draft.additional_reminder_hours??''} onChange={event=>setDraft(current=>({...current,additional_reminder_hours:event.target.value===''?null:Number(event.target.value)}))} className="min-h-11 rounded-xl border px-3" /></label>
          <label className="grid gap-1 text-xs font-semibold">שעת התחלת שקט<input type="time" value={draft.quiet_hours_start} onChange={event=>setDraft(current=>({...current,quiet_hours_start:event.target.value}))} className="min-h-11 rounded-xl border px-3" /></label>
          <label className="grid gap-1 text-xs font-semibold">שעת סיום שקט<input type="time" value={draft.quiet_hours_end} onChange={event=>setDraft(current=>({...current,quiet_hours_end:event.target.value}))} className="min-h-11 rounded-xl border px-3" /></label>
        </div>

        <div className="rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4 text-xs leading-6 text-[#755f64]">
          <p className="font-bold">סטטוס ספק</p>
          <p>מותאם לספקים · WhatsApp Cloud מוגדר אינטגרטיבית לעתיד בלבד · ללא פרטי Meta.</p>
        </div>
        <button type="submit" disabled={saving} className="min-h-11 w-full rounded-xl bg-[#5a2439] px-4 text-sm font-semibold text-white disabled:opacity-50">{saving?'שומר...':'שמירת הגדרות תקשורת'}</button>
        {message&&<p role="status" className="text-xs text-[#48634b]">{message}</p>}
      </form>
    </section>
  );
}
