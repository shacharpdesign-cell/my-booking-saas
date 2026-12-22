'use client';

import { useMemo, useState } from 'react';
import NotificationCenter from './NotificationCenter.jsx';

const TABS = [
  ['dashboard','סקירה'],
  ['calendar','יומן'],
  ['customers','לקוחות'],
  ['growth','הזדמנויות לצמיחה'],
  ['notifications','התראות'],
  ['fitness','כיתות FIT'],
  ['services','שירותים וזמינות'],
];

function toDateKey(date) {
  return date.toISOString().slice(0,10);
}

function addDays(dateKey, count) {
  const date = new Date(`${dateKey}T12:00:00Z`);
  date.setUTCDate(date.getUTCDate() + count);
  return toDateKey(date);
}

function startOfWeek(dateKey) {
  const date = new Date(`${dateKey}T12:00:00Z`);
  const day = date.getUTCDay();
  const sunday = day === 0 ? 0 : -day;
  date.setUTCDate(date.getUTCDate() + sunday);
  return toDateKey(date);
}

function rangeFor(value, baseDate) {
  if (value === 'today') return [baseDate, baseDate];
  if (value === 'week') {
    const start = startOfWeek(baseDate);
    return [start, addDays(start,6)];
  }
  if (value === 'previous-month') {
    const date = new Date(`${baseDate}T12:00:00Z`);
    const first = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth()-1, 1));
    const last = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), 0));
    return [toDateKey(first),toDateKey(last)];
  }
  const date = new Date(`${baseDate}T12:00:00Z`);
  const first = new Date(Date.UTC(date.getUTCFullYear(),date.getUTCMonth(),1));
  const last = new Date(Date.UTC(date.getUTCFullYear(),date.getUTCMonth()+1,0));
  return [toDateKey(first),toDateKey(last)];
}

function statusLabel(status) {
  return status === 'completed' ? 'הושלם' : status === 'cancelled' ? 'בוטל' : status === 'no_show' ? 'אי-הגעה' : status === 'rescheduled' ? 'נדחה מועד' : 'מתוזמן';
}

export default function OwnerManagement({
  business,
  industry,
  formatPrice,
  formatDate,
  onUpdateSynthetic,
  onOpenCustomer,
  onCreateAppointment,
  onCancelAppointment,
  onRescheduleAppointment,
  onAttendance,
  onEditServices,
  stateAppointments,
}) {
  const data = business?.syntheticData;
  const [tab,setTab] = useState(industry === 'fit' ? 'dashboard' : 'dashboard');
  const [range,setRange] = useState('month');
  const [calendarMode,setCalendarMode] = useState('day');
  const [selectedDate,setSelectedDate] = useState(data?.baseDate || toDateKey(new Date()));
  const [serviceFilter,setServiceFilter] = useState('all');
  const [statusFilter,setStatusFilter] = useState('all');
  const [customerQuery,setCustomerQuery] = useState('');
  const [selectedCustomerId,setSelectedCustomerId] = useState(null);
  const [manualOpen,setManualOpen] = useState(false);
  const [manualCustomer,setManualCustomer] = useState('לקוח בדמו');
  const [manualPhone,setManualPhone] = useState('0500000000');
  const [manualService,setManualService] = useState(business?.services?.[0]?.id || business?.syntheticData?.appointments?.[0]?.serviceId || '');
  const [manualTime,setManualTime] = useState('09:00');
  const [growthNotice,setGrowthNotice] = useState('');
  const [growthStage,setGrowthStage] = useState(0);

  const allAppointments = useMemo(() => {
    const synthetic = data?.appointments || [];
    const live = (stateAppointments || []).map((item)=>({...item,status:item.status === 'scheduled' ? 'scheduled' : item.status,industry:item.industry||industry,demoBusinessId:item.demoBusinessId||business?.id}));
    const ids = new Set(synthetic.map((item)=>item.id));
    return [...synthetic,...live.filter((item)=>!ids.has(item.id)&&item.demoBusinessId===business?.id&&item.industry===industry)].sort((a,b)=>`${a.date}${a.time}`.localeCompare(`${b.date}${b.time}`));
  },[data?.appointments,stateAppointments,business?.id,industry]);

  const [rangeStart,rangeEnd] = rangeFor(range,data?.baseDate || toDateKey(new Date()));
  const rangedAppointments = allAppointments.filter((item)=>item.date>=rangeStart&&item.date<=rangeEnd);
  const todayAppointments = allAppointments.filter((item)=>item.date===selectedDate);

  const filteredAppointments = todayAppointments.filter((item)=>{
    if (industry !== 'fit' && item.industry !== industry) return false;
    if (serviceFilter !== 'all' && item.serviceId !== serviceFilter) return false;
    if (statusFilter !== 'all' && item.status !== statusFilter) return false;
    return true;
  });

  const weekStart = startOfWeek(selectedDate);
  const weekDates = Array.from({length:7},(_,index)=>addDays(weekStart,index));

  const customers = useMemo(()=>{
    const source = data?.customers || [];
    const query = customerQuery.trim();
    return source.filter((customer)=>{
      if (!query) return true;
      return customer.name.includes(query)||customer.id.includes(query)||customer.maskedPhone.includes(query);
    }).map((customer)=>{
      const history = allAppointments.filter((item)=>item.customerId===customer.id||item.customerName===customer.name);
      const completed = history.filter((item)=>item.status==='completed');
      const cancelled = history.filter((item)=>item.status==='cancelled');
      const noShows = history.filter((item)=>item.status==='no_show');
      const upcoming = history.filter((item)=>['scheduled','rescheduled'].includes(item.status)&&item.date>=selectedDate);
      return {...customer,history,completed,upcoming,cancelled,noShows,spending:completed.reduce((sum,item)=>sum+Number(item.price||0),0)};
    });
  },[data?.customers,allAppointments,customerQuery,selectedDate]);

  const selectedCustomer = customers.find((customer)=>customer.id===selectedCustomerId)||null;

  function openCustomerProfile(customerId) {
    setSelectedCustomerId(customerId || null);
    setTab('customers');
    onOpenCustomer?.(customerId);
  }

  function updateAppointment(id, update) {
    if (update.attendance === 'confirmed') onAttendance?.(id);
    onUpdateSynthetic((businessCopy)=>({
      ...businessCopy,
      syntheticData:{
        ...businessCopy.syntheticData,
        appointments:businessCopy.syntheticData.appointments.map((item)=>item.id===id?{...item,...update}:item),
        actionHistory:[update.status==='cancelled'?`תור בוטל בדמו`:update.attendance==='confirmed'?`נוכחות אושרה בדמו`:`תור עודכן בדמו`,...businessCopy.syntheticData.actionHistory].slice(0,20),
      },
    }));
  }

  function cancelSelected(id) {
    updateAppointment(id,{status:'cancelled',attendance:'not_requested'});
    onCancelAppointment?.(id);
  }

  function rescheduleSelected(id) {
    const appointment = allAppointments.find((item)=>item.id===id);
    if (!appointment) return;
    const alternative = addDays(appointment.date,1);
    const result = onRescheduleAppointment?.(id,alternative,'09:30');
    if (!result) return;
    updateAppointment(id,{date:alternative,time:'09:30',status:'rescheduled',startMinutes:570,endMinutes:570+(appointment.duration||60)});
  }

  function createManual() {
    const service = business?.services?.find((item)=>item.id===manualService)||business?.syntheticData?.appointments?.find((item)=>item.serviceId===manualService);
    if (!service || !manualCustomer.trim()) return;
    const created=onCreateAppointment?.({customerName:manualCustomer,customerPhone:manualPhone,serviceId:service.id||manualService,dateKey:selectedDate,time:manualTime});
    if(created!==false)setManualOpen(false);
  }

  const todayCount = allAppointments.filter((item)=>item.date===selectedDate&&['scheduled','rescheduled'].includes(item.status)).length;
  const pendingAttendance = rangedAppointments.filter((item)=>item.attendance==='pending'||item.attendance==='awaiting_confirmation').length;
  const confirmedAttendance = rangedAppointments.filter((item)=>item.attendance==='confirmed').length;
  const rangedCompleted = rangedAppointments.filter((item)=>item.status==='completed');
  const rangedCancelled = rangedAppointments.filter((item)=>item.status==='cancelled');
  const rangedRevenue = rangedCompleted.reduce((sum,item)=>sum+Number(item.price||0),0);
  const returningCustomers = new Set(rangedAppointments.filter((item)=>data?.customers?.find((customer)=>customer.id===item.customerId)?.visits>1).map((item)=>item.customerId)).size;
  const newCustomers = Math.max(0,rangedAppointments.length>0?new Set(rangedAppointments.map((item)=>item.customerId)).size-returningCustomers:0);

  const recommendationStatus = (recommendation,status) => onUpdateSynthetic((businessCopy)=>({
    ...businessCopy,
    syntheticData:{
      ...businessCopy.syntheticData,
      recommendations:businessCopy.syntheticData.recommendations.map((item)=>item.id===recommendation.id?{...item,status,actionHistory:[...(item.actionHistory||[]),status==='completed'?'הושלם':status==='snoozed'?'השהה':status==='dismissed'?'נדחה':'נפתח']}:item),
      actionHistory:[`הזדמנות לצמיחה: ${recommendation.title} - ${status}`,...businessCopy.syntheticData.actionHistory].slice(0,20),
    },
  }));

  function acceptWaitlistOffer(recommendation) {
    const customer = data?.waitlistCustomers?.find((item)=>item.id===recommendation.customerId);
    if (!customer) return;
    const cancelledAppointment = [...allAppointments].reverse().find((item)=>item.status==='cancelled');
    if (!cancelledAppointment) return;
    onUpdateSynthetic((businessCopy)=>({
      ...businessCopy,
      syntheticData:{
        ...businessCopy.syntheticData,
        recommendations:businessCopy.syntheticData.recommendations.map((item)=>item.id===recommendation.id?{...item,status:'completed',actionHistory:[...(item.actionHistory||[]),'הצעה אושרה בדמו']}:item),
        appointments:[...businessCopy.syntheticData.appointments.map((item)=>item.status==='cancelled'&&item.id===cancelledAppointment.id?{...item,status:'scheduled',customerId:customer.id,customerName:customer.name,maskedPhone:customer.maskedPhone,attendance:'pending',waitlistOffer:true}:item),{id:`offer-${recommendation.id}-${Date.now()}`,customerId:customer.id,customerName:customer.name,maskedPhone:customer.maskedPhone,serviceId:cancelledAppointment.serviceId,serviceName:cancelledAppointment.serviceName,duration:cancelledAppointment.duration,price:cancelledAppointment.price,date:cancelledAppointment.date,time:cancelledAppointment.time,startMinutes:cancelledAppointment.startMinutes,endMinutes:cancelledAppointment.endMinutes,status:'scheduled',attendance:'pending',industry,demoBusinessId:businessCopy.id,waitlistOffer:true}],
        notifications:[{id:`waitlist-accepted-${recommendation.id}`,type:'waitlist',title:'הצעת המתנה אושרה',detail:customer.name,customerName:customer.name,recordId:recommendation.id,createdAt:new Date().toISOString(),priority:'high',read:false,actionStatus:'resolved',resolvedAction:true,businessId:businessCopy.id,industry},...(businessCopy.syntheticData.notifications||[])],
        actionHistory:[`הצעת המתנה אושרה ל-${customer.name}`,...businessCopy.syntheticData.actionHistory].slice(0,20),
      },
    }));
    setGrowthNotice(`הצעה דמו אושרה ל-${customer.name}. התור נוסף ליומן.`);
  }

  const visibleRecommendations = data?.recommendations?.filter((item)=>item.status==='open'||item.status==='snoozed')||[];
  const latestCancelled = [...rangedAppointments].reverse().find((item)=>item.status==='cancelled') || null;

  return (
    <section className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <p className="text-xs font-bold text-[#987a64]">ניהול {business?.name || ''}</p>
          <h2 className="mt-1 text-xl font-black text-[#4c2031]">מרכז הבעלים</h2>
        </div>
      </div>

      <nav className="hidden gap-2 overflow-x-auto pb-1 sm:flex" aria-label="ניווט ניהול">
        {TABS.filter(([key])=>key!=='fitness'||industry==='fit').map(([key,label])=>(
          <button key={key} type="button" onClick={()=>setTab(key)} className={`min-h-11 shrink-0 rounded-lg px-3 py-2 text-sm font-bold ${tab===key?'bg-[#5a2439] text-white':'border border-[#dfcfc5] bg-white text-[#603143]'}`} aria-pressed={tab===key}>{label}</button>
        ))}
      </nav>
      <details className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-2 sm:hidden">
        <summary className="flex min-h-11 cursor-pointer items-center justify-between px-3 text-sm font-bold text-[#603143]">
          <span>ניווט ניהול</span>
          <span>{TABS.find(([key])=>key===tab)?.[1]||'סקירה'}</span>
        </summary>
        <div className="grid grid-cols-2 gap-2 p-1 pt-2">
          {TABS.filter(([key])=>key!=='fitness'||industry==='fit').map(([key,label])=><button key={key} type="button" onClick={()=>setTab(key)} className={`min-h-11 rounded-lg px-3 text-xs font-bold ${tab===key?'bg-[#5a2439] text-white':'border border-[#eadbd2] bg-white text-[#603143]'}`} aria-pressed={tab===key}>{label}</button>)}
        </div>
      </details>

      {tab==='dashboard'&&(
        <div className="space-y-4">
          <div className="flex flex-wrap items-center gap-2">
            {[['today','היום'],['week','השבוע'],['month','החודש'],['previous-month','חודש קודם']].map(([key,label])=>
              <button key={key} type="button" onClick={()=>setRange(key)} className={`min-h-10 rounded-lg px-3 text-xs font-bold ${range===key?'bg-[#315145] text-white':'border border-[#dfcfc5] bg-white text-[#315145]'}`}>{label}</button>)
            }
          </div>
          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <button type="button" onClick={()=>setTab('calendar')} className="min-h-28 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#8a7165]">היום</p><p className="mt-2 text-3xl font-black">{todayCount}</p><p className="mt-1 text-xs text-[#755f64]">{industry==='fit'?'שיעורים ותפוסה':'תורים'}</p></button>
            <button type="button" onClick={()=>setTab('calendar')} className="min-h-28 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#8a7165]">עתידיים בטווח</p><p className="mt-2 text-3xl font-black">{rangedAppointments.filter((item)=>['scheduled','rescheduled'].includes(item.status)&&item.date>=rangeStart).length}</p></button>
            <div className="min-h-28 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">הכנסה משוערת לשירותים</p><p className="mt-2 text-xl font-black">{formatPrice(rangedRevenue)}</p><p className="mt-1 text-xs text-[#755f64]">לא כולל גבייה או חשבוניות</p></div>
            <div className="min-h-28 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">נוכחות ואי-הגעה</p><p className="mt-2 text-xl font-black">{confirmedAttendance} / {rangedAppointments.filter((item)=>item.status==='no_show').length}</p><p className="mt-1 text-xs text-[#755f64]">אושרו / לא הגיעו</p></div>
          </div>
          <div className="grid gap-3 md:grid-cols-3">
            <button type="button" onClick={()=>setTab('calendar')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#8a7165]">ממתין לאישור נוכחות</p><p className="mt-2 text-2xl font-black">{pendingAttendance}</p></button>
            <button type="button" onClick={()=>setTab('calendar')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#8a7165]">ביטולים בטווח</p><p className="mt-2 text-2xl font-black">{rangedCancelled.length}</p></button>
            <button type="button" onClick={()=>setTab('customers')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#8a7165]">לקוחות חוזרים / חדשים</p><p className="mt-2 text-2xl font-black">{returningCustomers} / {newCustomers}</p></button>
          </div>
          <section className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4">
            <div className="flex items-center justify-between gap-3"><h3 className="text-sm font-black">הזדמנויות קרובות</h3><button type="button" onClick={()=>setTab('growth')} className="text-xs font-bold text-[#5a2439]">לכל ההמלצות</button></div>
            <div className="mt-3 grid gap-2 md:grid-cols-2">{visibleRecommendations.slice(0,4).map((item)=><article key={item.id} className="rounded-lg border border-[#eadbd2] p-3"><p className="text-sm font-bold">{item.title}</p><p className="mt-1 text-xs leading-5 text-[#755f64]">{item.detail}</p><button type="button" onClick={()=>setTab('growth')} className="mt-3 min-h-10 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">צפייה ושליחת הצעה</button></article>)}</div>
          </section>
        </div>
      )}

      {tab==='calendar'&&(
        <div className="space-y-4">
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" onClick={()=>setSelectedDate(addDays(selectedDate,-1))} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3">היום הקודם</button>
            <input aria-label="תאריך יומן" type="date" value={selectedDate} onChange={(event)=>setSelectedDate(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3" />
            <button type="button" onClick={()=>setSelectedDate(addDays(selectedDate,1))} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3">היום הבא</button>
            <button type="button" onClick={()=>setCalendarMode('day')} className="min-h-11 rounded-lg px-3 text-xs font-bold" style={{background:calendarMode==='day'?'#315145':'#fff',color:calendarMode==='day'?'#fff':'#315145'}}>יום</button>
            <button type="button" onClick={()=>setCalendarMode('week')} className="min-h-11 rounded-lg px-3 text-xs font-bold" style={{background:calendarMode==='week'?'#315145':'#fff',color:calendarMode==='week'?'#fff':'#315145'}}>שבוע</button>
            <button type="button" onClick={()=>setManualOpen(true)} className="min-h-11 rounded-lg bg-[#5a2439] px-3 text-xs font-bold text-white">תור ידני</button>
          </div>
          <div className="grid gap-2 md:grid-cols-[1fr_1fr_180px]">
            <select aria-label="סינון שירות" value={serviceFilter} onChange={(event)=>setServiceFilter(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3"><option value="all">כל השירותים</option>{business?.services?.map((service)=><option key={service.id} value={service.id}>{service.name}</option>)}</select>
            <select aria-label="סינון סטטוס" value={statusFilter} onChange={(event)=>setStatusFilter(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3"><option value="all">כל הסטטוסים</option><option value="scheduled">מתוזמן</option><option value="completed">הושלם</option><option value="cancelled">בוטל</option><option value="rescheduled">נדחה מועד</option><option value="no_show">אי-הגעה</option></select>
            <button type="button" onClick={()=>{setSelectedDate(data?.baseDate||selectedDate);setServiceFilter('all');setStatusFilter('all')}} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">איפוס סינון</button>
          </div>
          {manualOpen&&<section className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><h3 className="text-sm font-black">יצירת תור בדמו</h3><div className="mt-3 grid gap-2 md:grid-cols-2"><input aria-label="שם לקוח לתור ידני" value={manualCustomer} onChange={(event)=>setManualCustomer(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3" /><input aria-label="טלפון לקוח לתור ידני" value={manualPhone} onChange={(event)=>setManualPhone(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3" dir="ltr" /><select aria-label="שירות לתור ידני" value={manualService} onChange={(event)=>setManualService(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3">{business?.services?.map((service)=><option key={service.id} value={service.id}>{service.name}</option>)}</select><input aria-label="שעת תור ידני" type="time" value={manualTime} onChange={(event)=>setManualTime(event.target.value)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3" /></div><div className="mt-3 flex gap-2"><button type="button" onClick={createManual} className="min-h-11 rounded-lg bg-[#315145] px-4 text-sm font-bold text-white">יצירה</button><button type="button" onClick={()=>setManualOpen(false)} className="min-h-11 rounded-lg border border-[#dfcfc5] px-4 text-sm font-bold">ביטול</button></div></section>}
          {calendarMode==='day'?<div className="grid gap-2">{filteredAppointments.length===0?<p className="rounded-xl border border-dashed border-[#d9c8bd] p-8 text-center text-sm text-[#755f64]">אין תורים תואמים לתאריך ולמסננים.</p>:filteredAppointments.map((item)=><article key={item.id} className={`grid gap-3 rounded-xl border p-4 sm:grid-cols-[90px_1fr_auto] ${item.status==='cancelled'?'border-[#e7c8c3] bg-[#fff8f6]':item.status==='completed'?'border-[#cbdcc9] bg-[#f7faf5]':'border-[#eadbd2] bg-[#fffdfa]'}`}><div><p className="text-lg font-black">{item.time}</p><p className="text-xs text-[#755f64]">{item.duration} דקות</p></div><button type="button" onClick={()=>openCustomerProfile(item.customerId)} className="text-right"><p className="font-bold text-[#4c2031]">{item.customerName}</p><p className="mt-1 text-xs text-[#755f64]">{item.serviceName} · {statusLabel(item.status)}</p></button><div className="flex flex-wrap gap-2">{item.status==='scheduled'&&<><button type="button" onClick={()=>rescheduleSelected(item.id)} className="min-h-10 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">שינוי מועד</button><button type="button" onClick={()=>cancelSelected(item.id)} className="min-h-10 rounded-lg border border-[#e1bab2] px-3 text-xs font-bold text-[#843e47]">ביטול</button><button type="button" onClick={()=>updateAppointment(item.id,{attendance:'confirmed'})} className="min-h-10 rounded-lg bg-[#315145] px-3 text-xs font-bold text-white">אישור נוכחות</button></>}</div></article>)}</div>:<div className="grid gap-2 lg:grid-cols-7">{weekDates.map((date)=>{const items=allAppointments.filter((item)=>item.date===date&&item.industry===industry&&(['all'].includes(statusFilter)||item.status===statusFilter)&&(serviceFilter==='all'||item.serviceId===serviceFilter));return <article key={date} onClick={()=>setSelectedDate(date)} className={`min-h-32 cursor-pointer rounded-xl border p-3 ${date===selectedDate?'border-[#5a2439] bg-[#fbf7f4]':'border-[#eadbd2] bg-[#fffdfa]'}`}><p className="text-xs font-bold">{formatDate(date)}</p><div className="mt-2 space-y-1">{items.slice(0,5).map((item)=><button type="button" key={item.id} onClick={(event)=>{event.stopPropagation();openCustomerProfile(item.customerId)}} className="block w-full truncate rounded-md bg-[#f2ece6] px-2 py-1 text-right text-[11px]"><span className="font-bold">{item.time}</span> · {item.customerName}</button>)}</div></article>})}</div>}
        </div>
      )}

      {tab==='customers'&&<div className="grid gap-4 lg:grid-cols-[280px_1fr]">
        <aside className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><label className="block text-xs font-bold">חיפוש לקוח<input aria-label="חיפוש לקוח" value={customerQuery} onChange={(event)=>setCustomerQuery(event.target.value)} className="mt-2 min-h-11 w-full rounded-lg border border-[#dfcfc5] px-3 text-sm" /></label><div className="mt-3 max-h-[520px] space-y-2 overflow-y-auto">{customers.slice(0,120).map((customer)=><button key={customer.id} type="button" onClick={()=>setSelectedCustomerId(customer.id)} className={`w-full rounded-lg border p-3 text-right ${selectedCustomerId===customer.id?'border-[#5a2439] bg-[#f8efea]':'border-[#eadbd2] bg-white'}`}><p className="text-sm font-bold">{customer.name}</p><p className="mt-1 text-xs text-[#755f64]">{customer.segment} · {customer.maskedPhone}</p></button>)}</div></aside>
        <section className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4">{selectedCustomer?<div><div className="flex flex-wrap items-start justify-between gap-3"><div><p className="text-xs text-[#987a64]">פרופיל לקוח</p><h3 className="mt-1 text-xl font-black">{selectedCustomer.name}</h3><p className="mt-1 text-sm text-[#755f64]" dir="ltr">{selectedCustomer.maskedPhone}</p></div><span className="rounded-full bg-[#edf2e9] px-3 py-1 text-xs font-bold">{selectedCustomer.segment}</span></div><div className="mt-4 grid grid-cols-2 gap-2 md:grid-cols-4"><div className="rounded-lg border border-[#eadbd2] p-3"><p className="text-xs">הושלמו</p><p className="mt-1 text-xl font-black">{selectedCustomer.completed.length}</p></div><div className="rounded-lg border border-[#eadbd2] p-3"><p className="text-xs">ביטולים</p><p className="mt-1 text-xl font-black">{selectedCustomer.cancelled.length}</p></div><div className="rounded-lg border border-[#eadbd2] p-3"><p className="text-xs">אי-הגעה</p><p className="mt-1 text-xl font-black">{selectedCustomer.noShows.length}</p></div><div className="rounded-lg border border-[#eadbd2] p-3"><p className="text-xs">הוצאה משוערת</p><p className="mt-1 text-lg font-black">{formatPrice(selectedCustomer.spending)}</p></div></div><div className="mt-4 grid gap-4 md:grid-cols-2"><section><h4 className="text-sm font-black">תורים עתידיים</h4><div className="mt-2 space-y-2">{selectedCustomer.upcoming.slice(0,8).map((item)=><button key={item.id} type="button" onClick={()=>setTab('calendar')} className="w-full rounded-lg border border-[#eadbd2] p-3 text-right"><p className="text-sm font-bold">{item.serviceName}</p><p className="mt-1 text-xs">{formatDate(item.date)} · {item.time}</p></button>)}</div></section><section><h4 className="text-sm font-black">היסטוריה</h4><div className="mt-2 max-h-64 space-y-2 overflow-y-auto">{selectedCustomer.history.slice(-12).reverse().map((item)=><div key={item.id} className="rounded-lg border border-[#eadbd2] p-3"><p className="text-sm font-bold">{item.serviceName}</p><p className="mt-1 text-xs text-[#755f64]">{formatDate(item.date)} · {statusLabel(item.status)}</p></div>)}</div></section></div></div>:<p className="p-8 text-center text-sm text-[#755f64]">בחרו לקוח להצגת ההיסטוריה והפרופיל.</p>}</section>
      </div>}

      {tab==='growth'&&<div className="space-y-3">{latestCancelled&&<section aria-label="כרטיס מקום שהתפנה" className="rounded-xl border border-[#e7c8c3] bg-[#fff8f6] p-4"><p className="text-xs font-bold text-[#987a64]">מקום שהתפנה</p><h3 className="mt-1 text-lg font-black">{latestCancelled.serviceName}</h3><p className="mt-2 text-sm">{formatDate(latestCancelled.date)} · {latestCancelled.time}</p><p className="mt-1 text-xs text-[#843e47]">בוטל על ידי: {latestCancelled.customerName}</p></section>}{growthNotice&&<p role="status" className="rounded-lg border border-[#d9e5d8] bg-[#f5f8f2] p-3 text-xs text-[#48634b]">{growthNotice}</p>}{visibleRecommendations.length===0?<p className="rounded-xl border border-dashed p-8 text-center">אין המלצות פעילות כרגע.</p>:visibleRecommendations.map((recommendation)=><article key={recommendation.id} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><div className="flex flex-wrap items-start justify-between gap-3"><div><p className="text-xs font-bold text-[#987a64]">{recommendation.type==='waitlist'?'מילוי מקום':'הזדמנות עסקית'}</p><h3 className="mt-1 text-lg font-black">{recommendation.title}</h3><p className="mt-2 text-sm leading-6 text-[#755f64]">{recommendation.detail}</p></div><span className="rounded-full bg-[#edf2e9] px-3 py-1 text-xs font-bold">{recommendation.status==='open'?'פתוחה':'הושהתה'}</span></div>{recommendation.type==='waitlist'&&<div className="mt-3 grid gap-2 md:grid-cols-3"><div className="rounded-lg border p-3"><p className="text-xs">לקוח עם הסכמה</p><p className="mt-1 font-bold">{data?.waitlistCustomers?.find((item)=>item.id===recommendation.customerId)?.name||'לקוח רשימת המתנה'}</p></div><div className="rounded-lg border p-3"><p className="text-xs">שירות</p><p className="mt-1 font-bold">{data?.waitlistCustomers?.find((item)=>item.id===recommendation.customerId)?.preferredService||business?.services?.[0]?.name}</p></div><div className="rounded-lg border p-3"><p className="text-xs">הכנסה פוטנציאלית</p><p className="mt-1 font-bold">{formatPrice(business?.services?.[0]?.price||0)}</p></div></div>}<div className="mt-3 flex flex-wrap gap-2">{growthStage===0&&<button type="button" onClick={()=>{setGrowthStage(1);setGrowthNotice('האישור נשלח כצעד דמו להפקת תצוגת הודעה.');}} className="min-h-11 rounded-lg bg-[#315145] px-4 text-xs font-bold text-white">אישור בעלים להצעה</button>}{growthStage===1&&<><button type="button" onClick={()=>setGrowthStage(2)} className="min-h-11 rounded-lg bg-[#315145] px-4 text-xs font-bold text-white">הצגת הודעה ללקוח</button><div className="w-full rounded-lg border border-[#d8c3b7] bg-[#fff] p-3 text-sm"><p className="text-xs font-bold text-[#987a64]">תצוגת הודעת דמו</p><p className="mt-2">שלום {data?.waitlistCustomers?.find((item)=>item.id===recommendation.customerId)?.name||'לקוח/ה'}, התפנה {recommendation.detail}. הצעה: {formatDate(latestCancelled?.date||data?.baseDate)} בשעה {latestCancelled?.time||'09:30'} — השירות: {latestCancelled?.serviceName||recommendation.detail}. לאשר?</p></div></>}{growthStage===2&&<button type="button" onClick={()=>{acceptWaitlistOffer(recommendation);setGrowthStage(3);}} className="min-h-11 rounded-lg bg-[#315145] px-4 text-xs font-bold text-white">לקוח אישר את ההצעה</button>}{growthStage===3&&<p role="status" className="min-h-11 rounded-lg border border-[#bfd2bd] bg-[#f4f8f1] px-4 py-3 text-xs font-bold text-[#48634b]">ההצעה אושרה והתור עודכן ביומן</p>}<button type="button" onClick={()=>recommendationStatus(recommendation,'snoozed')} className="min-h-11 rounded-lg border border-[#dfcfc5] px-4 text-xs font-bold">השהה</button><button type="button" onClick={()=>recommendationStatus(recommendation,'dismissed')} className="min-h-11 rounded-lg border border-[#dfcfc5] px-4 text-xs font-bold">דחייה</button></div></article>)}</div>}

      {tab==='notifications'&&<NotificationCenter business={business} setTab={setTab} setSelectedDate={setSelectedDate} setStatusFilter={setStatusFilter} onUpdateSynthetic={onUpdateSynthetic} />}

      {tab==='fitness'&&industry==='fit'&&<section className="space-y-3"><div className="flex flex-wrap items-center justify-between gap-2"><h3 className="text-sm font-black">לוח שיעורים יומי</h3><span className="text-xs text-[#755f64]">קיבולת משתנה לכל שיעור</span></div><div className="grid gap-3 lg:grid-cols-2">{(business?.fitSessions||business?.syntheticData?.fitSessions||[]).map((session)=>{const occupied=session.occupied||0;const full=occupied>=session.capacity;return <article key={session.id} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><div className="flex items-start justify-between gap-3"><div><p className="text-xs text-[#987a64]">{session.time}</p><h4 className="mt-1 text-lg font-black">{session.name}</h4></div><span className={`rounded-full px-3 py-1 text-xs font-bold ${full?'bg-[#f2ded8] text-[#843e47]':'bg-[#edf2e9] text-[#315145]'}`}>{full?'מלא':`${session.capacity-occupied} מקומות`}</span></div><p className="mt-2 text-xs text-[#755f64]">{occupied}/{session.capacity} משתתפים</p><details className="mt-3"><summary className="cursor-pointer text-xs font-bold">משתתפים ורשימת המתנה</summary><div className="mt-2 grid gap-2 sm:grid-cols-2"><div><p className="text-xs font-bold">משתתפים</p>{session.participants?.slice(0,20).map((name,index)=><p key={`${name}-${index}`} className="mt-1 text-xs">{name}</p>)}</div><div><p className="text-xs font-bold">רשימת המתנה</p>{session.waitlist?.slice(0,20).map((name,index)=><p key={`${name}-${index}`} className="mt-1 text-xs">{name}</p>)}</div></div></details>{session.cancelled?.length>0&&<p className="mt-2 text-xs text-[#843e47]">ביטולים רשומים: {session.cancelled.length}</p>}<div className="mt-3 flex flex-wrap gap-2"><button type="button" disabled={full} onClick={()=>onUpdateSynthetic((businessCopy)=>{const sessions=(businessCopy.fitSessions||businessCopy.syntheticData?.fitSessions||[]).map((item)=>item.id===session.id?{...item,occupied:Math.min(item.capacity,item.occupied+1),participants:[...(item.participants||[]),'מתאמן ידני בדמו']}:item);return {...businessCopy,fitSessions:sessions,syntheticData:{...businessCopy.syntheticData,fitSessions:sessions}}})} className="min-h-10 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold disabled:opacity-40">הרשמה ידנית</button>{occupied>0&&<button type="button" onClick={()=>onUpdateSynthetic((businessCopy)=>{const sessions=(businessCopy.fitSessions||businessCopy.syntheticData?.fitSessions||[]).map((item)=>item.id===session.id?{...item,occupied:Math.max(0,item.occupied-1),cancelled:[...(item.cancelled||[]),'ביטול ידני בדמו']}:item);return {...businessCopy,fitSessions:sessions,syntheticData:{...businessCopy.syntheticData,fitSessions:sessions}}})} className="min-h-10 rounded-lg border border-[#e1bab2] px-3 text-xs font-bold text-[#843e47]">ביטול הרשמה</button>}</div></article>})}</div></section>}

      {tab==='services'&&<section className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4"><div className="flex items-center justify-between gap-3"><h3 className="text-sm font-black">שירותים</h3><button type="button" onClick={onEditServices} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 text-xs font-bold">עריכה קיימת</button></div><div className="mt-3 grid gap-2 md:grid-cols-2">{business?.services?.map((service)=><article key={service.id} className="rounded-lg border border-[#eadbd2] p-3"><p className="font-bold">{service.name}</p><p className="mt-1 text-xs text-[#755f64]">{service.duration} דקות · {formatPrice(service.price)} · פעיל בדמו</p></article>)}</div></section>}
    </section>
  );
}
