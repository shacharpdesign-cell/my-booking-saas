'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '../../lib/supabase';

const EVENT_LABELS: Record<string, string> = {
  booking_created:'הזמנה חדשה', booking_confirmed:'הזמנה אושרה',
  attendance_confirmation_requested:'אישור נוכחות נדרש', attendance_confirmed:'נוכחות אושרה',
  appointment_reminder_due:'תזכורת לתור', appointment_rescheduled:'תור שונה',
  appointment_cancelled:'תור בוטל', group_fitness_registration_created:'הרשמה לשיעור',
  group_fitness_registration_cancelled:'הרשמה בוטלה', group_fitness_capacity_available:'מקום פנוי בשיעור',
  smart_growth_opportunity_created:'הזדמנות Smart Growth', owner_notification:'עדכון עסקי',
};

type NotificationRow = {
  id:string; event_type:string; event_identity:string; payload:Record<string, unknown>;
  link_type:string|null; link_reference:string|null; is_read:boolean; created_at:string;
  operational_status?:string|null; priority?:string|null; resolved_at?:string|null;
};

export default function NotificationCenter({ onNavigate }: { onNavigate: (view:string, reference?:string)=>void }) {
  const [rows,setRows] = useState<NotificationRow[]>([]);
  const [eventFilter,setEventFilter] = useState('');
  const [readFilter,setReadFilter] = useState('all');
  const [statusFilter,setStatusFilter] = useState('all');
  const [priorityFilter,setPriorityFilter] = useState('');
  const [dateFilter,setDateFilter] = useState('all');
  const [search,setSearch] = useState('');
  const [loading,setLoading] = useState(true);
  const [error,setError] = useState('');

  const load = useCallback(async () => {
    setLoading(true); setError('');
    try {
      const from = dateFilter==='week' ? new Date(Date.now()-7*86400000).toISOString() : dateFilter==='month' ? new Date(Date.now()-30*86400000).toISOString() : null;
      const supabase=getSupabase();
      const advanced=await supabase.rpc('notification_owner_list_advanced',{p_event_type:eventFilter||null,p_operational_status:statusFilter==='all'?null:statusFilter,p_is_read:readFilter==='all'?null:readFilter==='read',p_priority:priorityFilter||null,p_search:search.trim()||null,p_from:from,p_through:null,p_limit:100});
      if (!advanced.error) { setRows((advanced.data||[]) as NotificationRow[]); return; }
      const fallback=await supabase.rpc('notification_owner_list',{p_event_type:eventFilter||null,p_limit:50});
      if (fallback.error) throw fallback.error;
      setRows((fallback.data||[]) as NotificationRow[]);
    } catch {
      setError('מרכז ההתראות עדיין אינו זמין עד שהמיגרציה החדשה תותקן.');
    } finally { setLoading(false); }
  },[eventFilter,readFilter,statusFilter,priorityFilter,dateFilter,search]);

  useEffect(()=>{ window.queueMicrotask(()=>{ void load(); }); return ()=>{}; },[load]);

  async function markRead(id:string) {
    const { error:markError } = await getSupabase().rpc('notification_owner_mark_read',{ p_notification_id:id });
    if (!markError) setRows(current=>current.map(row=>row.id===id?{...row,is_read:true}:row));
  }

  async function resolve(id:string,resolutionType='completed') {
    const supabase=getSupabase();
    const { error:resolveError }=await supabase.rpc('notification_owner_resolve',{p_notification_id:id,p_resolution_type:resolutionType});
    if (!resolveError) setRows(current=>current.map(row=>row.id===id?{...row,is_read:true,operational_status:resolutionType==='dismissed'?'dismissed':resolutionType==='snoozed'?'snoozed':resolutionType==='expired'?'expired':'resolved',resolved_at:new Date().toISOString()}:row));
  }

  async function markAll() {
    const { error:markError } = await getSupabase().rpc('notification_owner_mark_all_read');
    if (!markError) setRows(current=>current.map(row=>({...row,is_read:true})));
  }

  async function decideCancellation(row:NotificationRow, decision:'automatic_refill'|'manual_refill'|'regular_booking'|'personal_lock') {
    let opportunityId = typeof row.payload?.opportunity_id === 'string' ? row.payload.opportunity_id : null;
    if (!opportunityId && row.event_type==='appointment_cancelled') {
      const supabase=getSupabase();
      const appointmentId=typeof row.payload?.appointment_id==='string'?row.payload.appointment_id:row.event_identity;
      const appointment=await supabase.from('appointments').select('id,start_time,end_time,service_id').eq('id',appointmentId).maybeSingle();
      if (!appointment.error && appointment.data?.start_time) {
        const start=appointment.data.start_time;
        const startDate=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Jerusalem',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date(start)).reduce((acc,part)=>{if(part.type==='year'||part.type==='month'||part.type==='day')acc[part.type]=part.value;return acc;},{} as Record<string,string>);
        const localDate=`${startDate.year}-${startDate.month}-${startDate.day}`;
        const localTime=new Intl.DateTimeFormat('en-GB',{timeZone:'Asia/Jerusalem',hour:'2-digit',minute:'2-digit',hour12:false}).format(new Date(start));
        const opportunities=await supabase.rpc('growth_owner_list_opportunities');
        const match=(opportunities.data||[]).find((item:{opportunity_type:string;opportunity_date:string;opportunity_start:string;opportunity_id:string})=>item.opportunity_type==='cancelled_slot'&&item.opportunity_date===localDate&&String(item.opportunity_start).slice(0,5)===localTime);
        opportunityId=match?.opportunity_id||null;
      }
    }
    if (!opportunityId) {
      await resolve(row.id,'completed');
      return;
    }
    const { error } = await getSupabase().rpc('owner_decide_cancelled_slot',{p_opportunity_id:opportunityId,p_decision:decision,p_customer_id:null});
    if (!error) await resolve(row.id,'completed');
  }

  async function reopenCancellation(row:NotificationRow) {
    const opportunityId = typeof row.payload?.opportunity_id === 'string' ? row.payload.opportunity_id : null;
    if (!opportunityId) return;
    const { error } = await getSupabase().rpc('owner_reopen_cancelled_slot',{p_opportunity_id:opportunityId});
    if (!error) {
      await resolve(row.id,'completed');
      setRows(current=>current.map(item=>item.id===row.id?{...item,operational_status:'resolved',is_read:true,resolved_at:new Date().toISOString()}:item));
    }
  }

  function navigate(row:NotificationRow) {
    void markRead(row.id);
    if (row.link_type==='appointment') onNavigate('calendar',row.link_reference||undefined);
    else if (row.link_type==='customer') onNavigate('customers',row.link_reference||undefined);
    else if (row.link_type==='class') onNavigate('calendar',row.link_reference||undefined);
    else if (row.link_type==='growth') onNavigate('smart-fill',row.link_reference||undefined);
  }

  const unread = rows.filter(row=>!row.is_read).length;
  return (
    <section className="space-y-5" aria-labelledby="notification-center-heading">
      <header className="flex items-end justify-between gap-3">
        <div>
          <p className="text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">התראות</p>
          <h2 id="notification-center-heading" className="mt-1 text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">מרכז ההתראות</h2>
        </div>
        <button type="button" onClick={()=>void markAll()} disabled={unread===0} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-2 text-xs font-semibold text-[#603143] disabled:opacity-50">סימון הכול כנקרא</button>
      </header>

      <div className="grid grid-cols-2 gap-2 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-3 lg:grid-cols-3">
        <label htmlFor="notification-event-filter" className="grid gap-1 text-xs font-semibold text-[#755f64]">סוג אירוע
          <select id="notification-event-filter" value={eventFilter} onChange={event=>setEventFilter(event.target.value)} className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-3 py-2 text-sm">
            <option value="">כל ההתראות</option>
            {Object.entries(EVENT_LABELS).map(([value,label])=><option key={value} value={value}>{label}</option>)}
          </select>
        </label>
        <label className="grid gap-1 text-xs font-semibold text-[#755f64]">קריאה
          <select aria-label="סינון קריאה" value={readFilter} onChange={event=>setReadFilter(event.target.value)} className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-3 text-sm"><option value="all">הכל</option><option value="unread">לא נקראו</option><option value="read">נקראו</option></select>
        </label>
        <label className="grid gap-1 text-xs font-semibold text-[#755f64]">טיפול
          <select aria-label="סינון טיפול" value={statusFilter} onChange={event=>setStatusFilter(event.target.value)} className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-3 text-sm"><option value="all">הכל</option><option value="open">דורש טיפול</option><option value="resolved">טופל</option><option value="dismissed">נדחה</option><option value="snoozed">דחייה זמנית</option><option value="expired">פג תוקף</option></select>
        </label>
        <label className="grid gap-1 text-xs font-semibold text-[#755f64]">עדיפות
          <select aria-label="סינון עדיפות" value={priorityFilter} onChange={event=>setPriorityFilter(event.target.value)} className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-3 text-sm"><option value="">כל העדיפויות</option><option value="high">גבוהה</option><option value="medium">בינונית</option><option value="normal">רגילה</option><option value="low">נמוכה</option></select>
        </label>
        <label className="grid gap-1 text-xs font-semibold text-[#755f64]">תקופה
          <select aria-label="סינון תקופה" value={dateFilter} onChange={event=>setDateFilter(event.target.value)} className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-3 text-sm"><option value="all">כל התאריכים</option><option value="week">7 ימים אחרונים</option><option value="month">30 ימים אחרונים</option></select>
        </label>
        <label className="grid gap-1 text-xs font-semibold text-[#755f64]">חיפוש
          <input aria-label="חיפוש התראות" value={search} onChange={event=>setSearch(event.target.value)} placeholder="לקוח, אירוע או תוכן" className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-3 text-sm" />
        </label>
        <button type="button" onClick={()=>{setEventFilter('');setReadFilter('all');setStatusFilter('all');setPriorityFilter('');setDateFilter('all');setSearch('');}} className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-xs font-bold sm:col-span-2 lg:col-span-3">ניקוי מסננים</button>
        {unread>0 && <span className="sm:col-span-2 lg:col-span-3 rounded-full bg-[#5a2439] px-3 py-1 text-center text-xs font-bold text-white">{unread} לא נקראו</span>}
      </div>

      {loading && <p role="status" className="rounded-2xl border border-[#eadbd2] bg-white p-5 text-sm text-[#806d70]">טוען התראות...</p>}
      {error && <p role="alert" className="rounded-2xl border border-[#e7c8c3] bg-[#fff5f2] p-5 text-sm text-[#843e47]">{error}</p>}
      {!loading&&!error&&rows.length===0 && <p className="rounded-2xl border border-dashed border-[#d9c8bd] bg-[#fffdfa] px-5 py-10 text-center text-sm text-[#846f70]">אין התראות קיימות.</p>}

      {!loading&&!error&&rows.length>0&&(
        <div className="grid grid-cols-3 gap-2">
          <div className="border-r-4 border-[#b77669] px-3 py-2"><p className="text-[10px] text-[#806d70]">דורש טיפול</p><p className="mt-1 text-xl font-bold">{rows.filter(row=>row.operational_status==='open'||!row.operational_status).length}</p></div>
          <div className="border-r-4 border-[#94a78d] px-3 py-2"><p className="text-[10px] text-[#806d70]">עדכונים</p><p className="mt-1 text-xl font-bold">{rows.filter(row=>row.operational_status==='resolved'&&row.event_type==='owner_notification').length}</p></div>
          <div className="border-r-4 border-[#d0c1b8] px-3 py-2"><p className="text-[10px] text-[#806d70]">טופל</p><p className="mt-1 text-xl font-bold">{rows.filter(row=>row.operational_status==='resolved').length}</p></div>
        </div>
      )}

      <div className="space-y-3">
        {rows.map(row=>{
          const payload=row.payload||{};
          const title=typeof payload.title==='string'?payload.title:(EVENT_LABELS[row.event_type]||'עדכון חדש');
          const body=typeof payload.body==='string'?payload.body:'';
          return (
            <article key={row.id} className={`rounded-2xl border p-4 ${row.is_read?'border-[#eadbd2] bg-[#fffdfa]':'border-[#d6bcae] bg-[#fbf6f1] shadow-[0_7px_20px_rgba(72,37,47,0.05)]'}`}>
              <div className="flex items-start justify-between gap-3">
                <button type="button" onClick={()=>navigate(row)} className="min-w-0 flex-1 text-right">
                  <div className="flex flex-wrap items-center gap-2">
                    <p className="text-sm font-bold text-[#4c2031]">{title}</p>
                    {!row.is_read&&<span className="rounded-full bg-[#edf2e9] px-2 py-0.5 text-[10px] font-bold text-[#48634b]">לא נקראה</span>}
                    {row.priority==='high'&&<span className="rounded-full bg-[#f2ded8] px-2 py-0.5 text-[10px] font-bold text-[#843e47]">עדיפות גבוהה</span>}
                    <span className="rounded-full bg-[#f4eee7] px-2 py-0.5 text-[10px] font-bold text-[#806d70]">{row.operational_status==='open'||!row.operational_status?'דורש טיפול':row.operational_status==='resolved'?'טופל':row.operational_status==='dismissed'?'נדחה':row.operational_status==='snoozed'?'דחייה זמנית':'פג תוקף'}</span>
                  </div>
                  {body&&<p className="mt-1 text-xs leading-6 text-[#78666a]">{body}</p>}
                  <time className="mt-2 block text-[10px] text-[#9a8076]" dateTime={row.created_at}>{new Intl.DateTimeFormat('he-IL',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Jerusalem'}).format(new Date(row.created_at))}</time>
                </button>
                <div className="flex shrink-0 flex-col gap-2">
                  {(row.operational_status==='open'||!row.operational_status)&&row.event_type==='appointment_cancelled'&&<>
                    <button type="button" onClick={()=>void decideCancellation(row,'automatic_refill')} className="min-h-11 rounded-xl bg-[#315145] px-3 text-xs font-bold text-white">מילוי אוטומטי</button>
                    <button type="button" onClick={()=>void decideCancellation(row,'manual_refill')} className="min-h-11 rounded-xl border border-[#b8c8b6] px-3 text-xs font-semibold text-[#315145]">מילוי ידני</button>
                    <button type="button" onClick={()=>void decideCancellation(row,'regular_booking')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-xs font-semibold text-[#603143]">פתוח להזמנה רגילה</button>
                    <button type="button" onClick={()=>void decideCancellation(row,'personal_lock')} className="min-h-11 rounded-xl border border-[#b57668] px-3 text-xs font-semibold text-[#7d433f]">נעילה אישית</button>
                    <button type="button" onClick={()=>void reopenCancellation(row)} className="min-h-11 rounded-xl px-3 text-xs font-semibold text-[#603143] underline underline-offset-4">פתיחה מחדש</button>
                  </>}
                  {(row.operational_status==='open'||!row.operational_status)&&row.event_type!=='appointment_cancelled'&&<button type="button" onClick={()=>navigate(row)} className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-xs font-semibold text-[#603143]">פתיחת פרטים</button>}
                </div>
              </div>
            </article>
          );
        })}
      </div>
    </section>
  );
}
