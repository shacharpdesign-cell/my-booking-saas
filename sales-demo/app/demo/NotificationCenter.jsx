'use client';

import { useState } from 'react';

const TYPE_LABELS = {
  new_booking:'תור חדש',
  cancellation:'ביטול',
  attendance_pending:'נוכחות',
  reschedule:'שינוי מועד',
  waitlist:'רשימת המתנה',
  smart_growth:'הזדמנויות לצמיחה',
  fitness:'פיטנס',
  informational:'עדכון',
};

function formatTimestamp(createdAt) {
  if (!createdAt) return '';
  const date = new Date(createdAt);
  if (Number.isNaN(date.getTime())) return createdAt;
  return new Intl.DateTimeFormat('he-IL', { day:'numeric', month:'short', hour:'2-digit', minute:'2-digit', timeZone:'UTC' }).format(date);
}

export default function NotificationCenter({ business, setTab, setSelectedDate, setStatusFilter, onUpdateSynthetic }) {
  const data = business?.syntheticData;
  const [filter,setFilter] = useState('all');
  const [typeFilter,setTypeFilter] = useState('all');
  const [dateFilter,setDateFilter] = useState('all');
  const [priorityFilter,setPriorityFilter] = useState('all');
  const [search,setSearch] = useState('');
  const [pushPreviewStatus,setPushPreviewStatus] = useState('');

  const notifications = (() => {
    const now = data?.baseDate ? new Date(`${data.baseDate}T12:00:00Z`) : new Date();
    const cutoff = new Date(now);
    if (dateFilter === 'today') cutoff.setUTCDate(cutoff.getUTCDate());
    if (dateFilter === 'week') cutoff.setUTCDate(cutoff.getUTCDate()-7);
    if (dateFilter === 'month') cutoff.setUTCDate(cutoff.getUTCDate()-30);

    return (data?.notifications || []).filter((item) => {
      if (business?.id && item.businessId && item.businessId !== business.id) return false;
      if (filter === 'attention' && item.actionStatus !== 'open') return false;
      if (filter === 'unread' && item.read) return false;
      if (filter === 'resolved' && item.actionStatus !== 'resolved') return false;
      if (typeFilter !== 'all' && item.type !== typeFilter) return false;
      if (priorityFilter !== 'all' && item.priority !== priorityFilter) return false;
      if (dateFilter !== 'all') {
        const itemDate = new Date(item.createdAt || `${item.date}T12:00:00Z`);
        if (itemDate < cutoff) return false;
      }
      const query = search.trim();
      if (query) {
        const haystack = `${item.title||''} ${item.detail||''} ${item.customerName||''} ${TYPE_LABELS[item.type]||''}`;
        if (!haystack.includes(query)) return false;
      }
      return true;
    }).sort((a,b)=>String(b.createdAt||b.date||'').localeCompare(String(a.createdAt||a.date||'')));
  })();

  const unreadCount = (data?.notifications || []).filter((item)=>!item.read && (!item.businessId || item.businessId===business?.id)).length;
  const attentionCount = notifications.filter((item)=>item.actionStatus==='open').length;
  const resolvedCount = notifications.filter((item)=>item.actionStatus==='resolved').length;

  const resolvedItems = notifications.filter((item)=>item.actionStatus==='resolved');
  const groups = [
    { key:'attention', title:'דורש טיפול', items:notifications.filter((item)=>item.actionStatus==='open') },
    { key:'recent', title:'עדכונים אחרונים', items:resolvedItems.filter((item)=>!item.resolvedAction) },
    { key:'resolved', title:'פעולות שטופלו', items:resolvedItems.filter((item)=>item.resolvedAction) },
  ];

  function resetFilters() {
    setFilter('all'); setTypeFilter('all'); setDateFilter('all'); setPriorityFilter('all'); setSearch('');
  }

  function markRead(id) {
    onUpdateSynthetic((businessCopy)=>({
      ...businessCopy,
      syntheticData:{...businessCopy.syntheticData,notifications:(businessCopy.syntheticData.notifications||[]).map((item)=>item.id===id?{...item,read:true}:item)},
    }));
  }

  function previewSyntheticPush() {
    const createdAt = new Date().toISOString();
    onUpdateSynthetic((businessCopy)=>({
      ...businessCopy,
      syntheticData:{
        ...businessCopy.syntheticData,
        notifications:[{
          id:`push-preview-${Date.now()}`,
          businessId:business?.id,
          type:'new_booking',
          title:'התראת דמו: הזמנה חדשה',
          detail:'אירוע סימולציה בלבד - לא נשלחה הודעת Push אמיתית.',
          createdAt,
          date:businessCopy.syntheticData?.baseDate,
          read:false,
          actionStatus:'open',
          priority:'normal',
        },...(businessCopy.syntheticData.notifications||[])],
      },
    }));
    setPushPreviewStatus('תצוגת Push הדמו נוספה למרכז ההתראות בלבד.');
  }

  function markAllRead() {
    onUpdateSynthetic((businessCopy)=>({
      ...businessCopy,
      syntheticData:{...businessCopy.syntheticData,notifications:(businessCopy.syntheticData.notifications||[]).map((item)=>({...item,read:true}))},
    }));
  }

  function resolveNotification(id) {
    onUpdateSynthetic((businessCopy)=>({
      ...businessCopy,
      syntheticData:{...businessCopy.syntheticData,notifications:(businessCopy.syntheticData.notifications||[]).map((item)=>item.id===id?{...item,actionStatus:'resolved',resolvedAction:true,read:true}:item)},
    }));
  }

  function openNotification(item) {
    markRead(item.id);
    if (item.type === 'cancellation') {
      setStatusFilter('cancelled');
      setSelectedDate(item.date);
      setTab('calendar');
      return;
    }
    if (item.type === 'attendance_pending' || item.type === 'new_booking' || item.type === 'reschedule') {
      setStatusFilter(item.type === 'reschedule' ? 'rescheduled' : item.type === 'cancellation' ? 'cancelled' : 'all');
      setSelectedDate(item.date);
      setTab('calendar');
      return;
    }
    if (item.type === 'waitlist' || item.type === 'smart_growth') {
      setTab('growth');
      return;
    }
    if (item.type === 'fitness') {
      setTab('fitness');
      return;
    }
    setTab('calendar');
  }

  function actionLabel(item) {
    if (item.type === 'new_booking') return 'פתיחת התור ביומן';
    if (item.type === 'cancellation') return 'פתיחת הזדמנות לזמן פנוי';
    if (item.type === 'attendance_pending') return 'פתיחת פרטי הנוכחות';
    if (item.type === 'reschedule') return 'צפייה במועד המעודכן';
    if (item.type === 'waitlist') return 'פתיחת בקשת המתנה';
    if (item.type === 'smart_growth') return 'פתיחת המלצת צמיחה';
    if (item.type === 'fitness') return 'פתיחת השיעור ומשתתפים';
    return 'פתיחת פרטים';
  }

  const visibleTypes = Array.from(new Set((data?.notifications||[]).map((item)=>item.type))).filter(Boolean);

  return (
    <section className="space-y-4">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h3 className="text-lg font-black text-[#4c2031]">מרכז התראות</h3>
          <p className="mt-1 text-xs text-[#755f64]">אירועים עסקיים מהיומן ומהרשימות</p>
        </div>
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={previewSyntheticPush} className="min-h-11 rounded-lg border border-[#9ab0a0] bg-[#f7faf5] px-3 text-xs font-bold text-[#315145]">תצוגת Push דמו</button>
          <button type="button" onClick={markAllRead} className="min-h-11 rounded-lg border border-[#dfcfc5] bg-white px-3 text-xs font-bold text-[#603143]">סימון הכול כנקרא</button>
        </div>
      </div>

      {pushPreviewStatus&&<p role="status" className="rounded-lg border border-[#cad8c6] bg-[#f7faf5] px-3 py-2 text-xs text-[#48634b]">{pushPreviewStatus}</p>}

      <div className="grid grid-cols-3 gap-2">
        <div className="rounded-lg border border-[#eadbd2] bg-[#fffdfa] p-3"><p className="text-[11px] text-[#755f64]">לא נקראו</p><p className="mt-1 text-xl font-black">{unreadCount}</p></div>
        <div className="rounded-lg border border-[#e5bfb6] bg-[#fff8f6] p-3"><p className="text-[11px] text-[#843e47]">דורשות טיפול</p><p className="mt-1 text-xl font-black">{attentionCount}</p></div>
        <div className="rounded-lg border border-[#cad8c6] bg-[#f7faf5] p-3"><p className="text-[11px] text-[#48634b]">טופלו</p><p className="mt-1 text-xl font-black">{resolvedCount}</p></div>
      </div>

      <details className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-3">
        <summary className="min-h-11 cursor-pointer px-2 py-3 text-sm font-bold text-[#603143]">מסננים</summary>
      <div className="mt-2 grid gap-2 md:grid-cols-3">
        <select aria-label="סינון קבוצה" value={filter} onChange={(event)=>setFilter(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-sm"><option value="all">כל ההתראות</option><option value="attention">דורשות טיפול</option><option value="unread">לא נקראו</option><option value="resolved">תפוּלו</option></select>
        <select aria-label="סינון סוג התראה" value={typeFilter} onChange={(event)=>setTypeFilter(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-sm"><option value="all">כל סוגי ההתראות</option>{visibleTypes.map((type)=><option key={type} value={type}>{TYPE_LABELS[type]||type}</option>)}</select>
        <select aria-label="סינון תקופה" value={dateFilter} onChange={(event)=>setDateFilter(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-sm"><option value="all">כל התאריכים</option><option value="today">היום</option><option value="week">7 ימים אחרונים</option><option value="month">30 ימים אחרונים</option></select>
        <select aria-label="סינון עדיפות" value={priorityFilter} onChange={(event)=>setPriorityFilter(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-sm"><option value="all">כל העדיפויות</option><option value="high">גבוהה</option><option value="medium">בינונית</option><option value="normal">רגילה</option></select>
        <label className="md:col-span-2 text-xs font-bold">חיפוש לקוח או התראה
          <input aria-label="חיפוש התראות" value={search} onChange={(event)=>setSearch(event.target.value)} className="mt-1 min-h-11 w-full rounded-lg border border-[#dfcfc5] px-3 text-sm font-normal" placeholder="שם לקוח או סוג אירוע" />
        </label>
        <button type="button" onClick={resetFilters} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold md:col-span-3">ניקוי מסננים</button>
      </div>
      </details>

      {notifications.length === 0 ? (
        <p className="rounded-xl border border-dashed border-[#d9c8bd] p-8 text-center text-sm text-[#755f64]">אין התראות התואמות למסננים.</p>
      ) : (
        <div className="space-y-5">
          {groups.map((group)=>group.items.length>0&&(
            <section key={group.key}>
              <div className="mb-2 flex items-center justify-between"><h4 className="text-sm font-black text-[#4c2031]">{group.title}</h4><span className="text-xs text-[#755f64]">{group.items.length}</span></div>
              <div className="space-y-2">
                {group.items.map((item)=>{
                  const unresolved = item.actionStatus==='open';
                  return (
                    <article key={item.id} className={`rounded-xl border p-3 ${!item.read?'border-[#b7c6b1] bg-[#fbfdf9]':'border-[#eadbd2] bg-white'}`}>
                      <div className="grid gap-3 sm:grid-cols-[1fr_auto]">
                        <button type="button" onClick={()=>openNotification(item)} className="min-w-0 text-right">
                          <div className="flex flex-wrap items-center gap-2">
                            <span className={`h-2.5 w-2.5 rounded-full ${unresolved?'bg-[#b86a55]':'bg-[#91a78a]'}`} />
                            <p className="font-black text-[#4c2031]">{item.title}</p>
                            {!item.read&&<span className="rounded-full bg-[#edf2e9] px-2 py-0.5 text-[10px] font-bold text-[#48634b]">לא נקראה</span>}
                            {item.priority==='high'&&<span className="rounded-full bg-[#f2ded8] px-2 py-0.5 text-[10px] font-bold text-[#843e47]">עדיפות גבוהה</span>}
                          </div>
                          <p className="mt-1 text-sm text-[#755f64]">{item.detail}</p>
                          <p className="mt-1 text-xs text-[#987d72]" dir="rtl">{formatTimestamp(item.createdAt || item.date)}</p>
                          <p className="mt-2 text-xs font-bold text-[#315848]">{actionLabel(item)}</p>
                        </button>
                        <div className="flex flex-wrap gap-2 sm:flex-col sm:items-end">
                          {item.type==='cancellation'&&unresolved&&<>
                            <button type="button" onClick={()=>openNotification(item)} className="min-h-10 rounded-lg bg-[#315145] px-3 text-xs font-bold text-white">Smart Fill אוטומטי</button>
                            <button type="button" onClick={()=>openNotification(item)} className="min-h-10 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">בחירת לקוח</button>
                            <button type="button" onClick={()=>resolveNotification(item.id)} className="min-h-10 rounded-lg border border-[#9ab0a0] px-3 text-xs font-bold">השאר פינוי פתוח</button>
                            <button type="button" onClick={()=>resolveNotification(item.id)} className="min-h-10 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">נעל לזמן אישי</button>
                          </>}
                          {item.type!=='cancellation'&&unresolved&&<button type="button" onClick={()=>openNotification(item)} className="min-h-10 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">פתיחת פרטים</button>}
                        </div>
                      </div>
                    </article>
                  );
                })}
              </div>
            </section>
          ))}
        </div>
      )}
    </section>
  );
}
