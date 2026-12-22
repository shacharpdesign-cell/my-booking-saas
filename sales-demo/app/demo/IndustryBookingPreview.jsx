'use client';

import { useEffect, useState } from 'react';

export const INDUSTRIES = [
  { id: 'barber', name: 'BARBER', hebrew: 'ספרות וטיפוח שיער', description: 'חוויית תספורת עריכה פרימיום', businessName: 'Atelier North' },
  { id: 'beauty', name: 'BEAUTY', hebrew: 'יופי וקוסמטיקה', description: 'טיפולים קוסמטיים בסגנון יוקרתי', businessName: 'Pearl & Bloom' },
  { id: 'fit', name: 'FIT', hebrew: 'סטודיו פיטנס קבוצתי', description: 'הרשמה לשיעורי כושר קבוצתיים', businessName: 'Forma Training' },
  { id: 'wellness', name: 'WELLNESS', hebrew: 'רפואה משלימה', description: 'תהליכי טיפוח, איזון והדרכה הוליסטיים', businessName: 'Sage & Root' },
];

export const INDUSTRY_SERVICES = {
  barber: [
    { id: 'barber-cut', name: 'תספורת ועיצוב', duration: 45, price: 180, category: 'תספורת' },
    { id: 'barber-blowdry', name: 'פן ועיצוב שיער', duration: 45, price: 220, category: 'סטיילינג' },
    { id: 'barber-color', name: 'צבע מלא', duration: 120, price: 420, category: 'צבע' },
    { id: 'barber-roots', name: 'צבע שורשים', duration: 90, price: 260, category: 'צבע' },
    { id: 'barber-treatment', name: 'טיפול ושיקום', duration: 60, price: 280, category: 'טיפול' },
  ],
  wellness: [
    { id:'wellness-acupuncture', name:'דיקור סיני', duration:60, price:280, category:'רפואה משלימה' },
    { id:'wellness-reflexology', name:'רפלקסולוגיה', duration:50, price:220, category:'רפלקסולוגיה' },
    { id:'wellness-shiatsu', name:'שיאצו', duration:60, price:260, category:'שיאצו' },
    { id:'wellness-massage', name:'עיסוי טיפולית', duration:75, price:320, category:'עיסוי' },
    { id:'wellness-naturopathy', name:'ייעוץ נטורופתיה', duration:45, price:300, category:'ייעוץ הוליסטי' },
  ],
  beauty: [
    { id: 'beauty-facial', name: 'ניקוי עמוק לפנים', duration: 60, price: 360, category: 'טיפול עור' },
    { id: 'beauty-glow', name: 'הידרציה וזוהר', duration: 50, price: 320, category: 'הידרציה' },
    { id: 'beauty-aging', name: 'טיפול פנים אנטי-אייגינג', duration: 75, price: 480, category: 'טיפול מתקדם' },
    { id: 'beauty-consult', name: 'ייעוץ עור אישי', duration: 30, price: 180, category: 'ייעוץ' },
    { id: 'beauty-brows', name: 'עיצוב גבות', duration: 30, price: 140, category: 'גבות' },
    { id: 'beauty-removal', name: 'הסרת שיער עדינה', duration: 30, price: 160, category: 'הסרת שיער' },
  ],
};

export const FIT_SESSIONS = [
  { id: 'fit-1', name: 'Power Reformer', time: '07:30', duration: 50, price: 180, capacity: 8, occupied: 5, mode: 'קבוצתי' },
  { id: 'fit-2', name: 'Strength 45', time: '12:00', duration: 45, price: 140, capacity: 6, occupied: 6, mode: 'קבוצתי' },
  { id: 'fit-3', name: 'Run & Mobility', time: '18:30', duration: 60, price: 160, capacity: 12, occupied: 4, mode: 'קבוצתי' },
];

export function IndustrySelector({ selectedIndustry, onSelect }) {
  return (
    <section aria-labelledby="industry-selector-title" className="mb-5 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4 sm:p-5">
      <p className="text-xs font-bold text-[#856b70]">עיצוב עמוד ההזמנות</p>
      <h2 id="industry-selector-title" className="mt-1 text-lg font-bold text-[#4c2031]">בחרו תחום עסקי לתצוגה</h2>
      <div className="mt-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        {INDUSTRIES.map((industry) => {
          const selected = selectedIndustry === industry.id;
          return (
            <button
              key={industry.id}
              type="button"
              aria-pressed={selected}
              onClick={() => onSelect(industry.id)}
              className={`min-h-28 rounded-xl border p-4 text-right transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] ${selected ? 'border-[#5a2439] bg-[#f7eee8] ring-1 ring-[#5a2439]' : 'border-[#eadbd2] bg-white hover:bg-[#faf6f2]'}`}
            >
              <span className="flex items-center justify-between gap-2"><strong className="text-sm text-[#4c2031]">{industry.name}</strong>{selected && <span className="rounded-full bg-[#5a2439] px-2 py-1 text-[10px] text-white">נבחר</span>}</span>
              <span className="mt-2 block text-sm font-semibold text-[#755f64]">{industry.hebrew}</span>
              <span className="mt-1 block text-xs leading-5 text-[#987d72]">{industry.description}</span>
            </button>
          );
        })}
      </div>
    </section>
  );
}

export function formatDemoPrice(price) {
  return new Intl.NumberFormat('he-IL', { style: 'currency', currency: 'ILS', maximumFractionDigits: 0 }).format(price);
}

export default function IndustryBookingPreview({
  industry,
  businessName,
  businessContact,
  businessAddress,
  businessHours,
  services,
  onReschedule,
  onCancel,
  selectedServiceId,
  setSelectedServiceId,
  selectedDate,
  setSelectedDate,
  selectedTime,
  setSelectedTime,
  slots,
  customerName,
  setCustomerName,
  customerPhone,
  setCustomerPhone,
  onBook,
  formatDate,
  fitRegistrations,
  fitSessions,
  onFitRegister,
  onFitWaitlist,
  onFitCancel,
  onFitReschedule,
  onDemand,
  attendanceStatus,
  onAttendanceConfirm,
}) {
  const [confirmed, setConfirmed] = useState(false);
  const [fitConfirmed, setFitConfirmed] = useState(false);
  const [registeredFitSessionId, setRegisteredFitSessionId] = useState('');
  const [fitRegistrationError, setFitRegistrationError] = useState('');
  const [fitHydrated, setFitHydrated] = useState(false);
  const [demandName, setDemandName] = useState('');
  const [demandPhone, setDemandPhone] = useState('0500000000');
  const [demandConsent, setDemandConsent] = useState(false);
  const [demandMessage, setDemandMessage] = useState('');

  const todayKey = (() => {
    const now = new Date();
    const local = new Date(now.getTime() - now.getTimezoneOffset() * 60000);
    return local.toISOString().slice(0,10);
  })();

  const getShiftedDate = (dateKey, offset) => {
    const date = new Date(`${dateKey}T12:00:00`);
    if (Number.isNaN(date.getTime())) return todayKey;
    date.setDate(date.getDate() + offset);
    const local = new Date(date.getTime() - date.getTimezoneOffset() * 60000);
    return local.toISOString().slice(0,10);
  };

  const moveDate = (offset) => {
    const next = getShiftedDate(selectedDate, offset);
    if (next < todayKey) return;
    setSelectedDate(next);
    setSelectedTime('');
  };

  useEffect(() => {
    if (industry === 'fit') queueMicrotask(() => setFitHydrated(true));
  }, [industry]);
  const selectedService = services.find((service) => service.id === selectedServiceId);

  const dateControl = (
    <div className="grid gap-2 text-sm font-semibold">
      <span>תאריך</span>
      <div className="grid grid-cols-[44px_minmax(0,1fr)_44px] items-center gap-2" dir="rtl">
        <button type="button" aria-label="היום הקודם" disabled={selectedDate <= todayKey} onClick={() => moveDate(-1)} className="grid min-h-11 w-11 place-items-center rounded-lg border border-[#eadbd2] bg-white text-lg font-black disabled:cursor-not-allowed disabled:opacity-40">›</button>
        <input type="date" aria-label="תאריך" min={todayKey} value={selectedDate} onChange={(event) => { const value = event.target.value; if (!value || value < todayKey) { setSelectedDate(todayKey); setSelectedTime(''); return; } setSelectedDate(value); setSelectedTime(''); }} className="min-h-12 w-full min-w-0 rounded-xl border px-3 py-3 text-sm" />
        <button type="button" aria-label="היום הבא" onClick={() => moveDate(1)} className="grid min-h-11 w-11 place-items-center rounded-lg border border-[#eadbd2] bg-white text-lg font-black">‹</button>
      </div>
    </div>
  );

  const timeControl = (
    <fieldset>
      <legend className="mb-2.5 text-sm font-semibold">שעות זמינות</legend>
      {slots.length ? (
        <div className="grid grid-cols-3 gap-2 sm:grid-cols-4">
          {slots.map((slot) => (
            <button key={slot} type="button" aria-pressed={selectedTime === slot} onClick={() => setSelectedTime(slot)} className={`min-h-11 rounded-lg border px-2 py-2 text-sm tabular-nums ${selectedTime === slot ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#eadbd2] bg-white hover:bg-[#f8efea]'}`}>{slot}</button>
          ))}
        </div>
      ) : (
        <div role="status" className="rounded-xl border border-dashed px-3 py-4 text-sm">
          <p className="text-center">אין שעות פנויות בתאריך זה.</p>
          <div className="mt-3 grid gap-2 sm:grid-cols-2">
            <input aria-label="שם לבקשת הזמנה" value={demandName} onChange={event=>setDemandName(event.target.value)} placeholder="שם מלא" className="min-h-11 rounded-lg border px-3" />
            <input aria-label="טלפון לבקשת הזמנה" dir="ltr" value={demandPhone} onChange={event=>setDemandPhone(event.target.value)} placeholder="050-0000000" className="min-h-11 rounded-lg border px-3 text-left" />
          </div>
          <label className="mt-3 flex items-start gap-2 text-xs"><input type="checkbox" checked={demandConsent} onChange={event=>setDemandConsent(event.target.checked)} /><span>מאשר/ת יצירת קשר בדמו בלבד.</span></label>
          {demandMessage && <p role="status" className="mt-2 text-xs">{demandMessage}</p>}
          <button type="button" disabled={!demandConsent || !demandName.trim()} onClick={()=>{ onDemand?.({ customerName:demandName, phone:demandPhone, serviceName:selectedService?.name, date:selectedDate }); setDemandMessage('בקשת ההזמנה נשמרה בדמו.'); setDemandName(''); setDemandConsent(false); }} className="mt-3 min-h-11 w-full rounded-lg bg-[#5a2439] px-3 py-2 text-xs font-bold text-white disabled:opacity-50">שליחת בקשת הזמנה בדמו</button>
        </div>
      )}
    </fieldset>
  );

  const formatBeautyHours = () => {
    if (!businessHours || typeof businessHours !== 'object') return 'א׳–ה׳ 09:00–18:00 · ו׳ 09:00–14:00 · שבת סגור';
    const dayNames = ['ראשון','שני','שלישי','רביעי','חמישי','שישי','שבת'];
    const openDays = dayNames.map((name, index) => {
      const day = businessHours[String(index)];
      if (!day?.is_open) return null;
      const intervals = day.intervals?.length ? day.intervals : [{start:day.start,end:day.end}];
      return `${name} ${intervals.map((interval) => `${interval.start}–${interval.end}`).join(', ')}`;
    }).filter(Boolean);
    return openDays.length ? openDays.join(' · ') : 'העסק סגור כרגע בכל ימי השבוע';
  };

  function submitFitRegistration(session) {
    setFitRegistrationError('');
    const persisted = onFitRegister(session.id, customerName, customerPhone);
    if (persisted) {
      setRegisteredFitSessionId(session.id);
      setFitConfirmed(true);
    } else {
      setFitRegistrationError('ההרשמה לא נוצרה. בדקו את הפרטים והקיבולת.');
    }
  }

  const detailsControl = (
    <div className="grid gap-3 sm:grid-cols-2">
      <label className="grid gap-1.5 text-xs font-semibold">שם לקוח דמו
        <input aria-label="שם לקוח דמו" value={customerName} onChange={(event) => setCustomerName(event.target.value)} className="min-h-12 rounded-xl border px-3 py-3 text-sm" />
      </label>
      <label className="grid gap-1.5 text-xs font-semibold">טלפון דמו
        <input aria-label="טלפון דמו" value={customerPhone} dir="ltr" onChange={(event) => setCustomerPhone(event.target.value)} className="min-h-12 rounded-xl border px-3 py-3 text-left text-sm" />
      </label>
    </div>
  );

  if (industry === 'fit') {
    const dynamicSessions = (fitSessions?.length ? fitSessions : FIT_SESSIONS.map((session) => ({ id:session.id, time:session.time, capacity:session.capacity, occupied:session.occupied }))).map((session, index) => {
      const service = services[index] || services[0] || FIT_SESSIONS[index] || FIT_SESSIONS[0];
      return { ...FIT_SESSIONS[index], ...session, id:session.id, name:service.name, duration:service.duration, price:service.price, mode:'קבוצתי' };
    });
    const registeredFitId = fitRegistrations[0] || registeredFitSessionId;
    const registeredSession = dynamicSessions.find((session) => session.id === registeredFitId) || dynamicSessions[0];

    if (fitConfirmed && registeredFitSessionId && registeredSession) {
      return (
        <section data-industry="fit" data-fit-hydrated={fitHydrated ? 'true' : 'false'} className="min-h-[620px] overflow-hidden bg-[#17191a] text-[#f3efe4] sm:rounded-2xl">
          <div className="grid min-h-[620px] place-items-center px-5 py-12">
            <div className="w-full max-w-[620px] border-y border-[#c9f34a]/30 py-10 text-center">
              <p className="text-[10px] font-black tracking-[0.22em] text-[#c9f34a]">{businessName || 'FORMA TRAINING'} · REGISTRATION CONFIRMED</p>
              <h2 className="mt-5 text-4xl font-black leading-tight sm:text-6xl">המקום שלך שמור</h2>
              <p className="mt-6 text-lg font-bold text-[#c9f34a]">{registeredSession.name}</p>
              <p className="mt-3 text-sm leading-8 text-white/75">{formatDate(selectedDate)} · {registeredSession.time}<br />{registeredSession.duration} דקות · {formatDemoPrice(registeredSession.price)}</p>
              <p className="mt-7 text-xs leading-6 text-white/55">הרשמת דמו בלבד. לא נשלחה הודעה ולא נעשה חיוב.</p>
              <div className="mx-auto mt-5 max-w-[420px] rounded-xl border border-white/15 bg-white/5 px-4 py-4 text-right"><p className="text-xs font-bold text-[#c9f34a]">אישור נוכחות · דמו</p><p className="mt-1 text-sm font-bold text-white">{attendanceStatus==='confirmed'?'נוכחות אושרה בדמו':attendanceStatus==='awaiting_confirmation'?'ממתין לאישור נוכחות':'לא נוצר'}</p>{attendanceStatus==='awaiting_confirmation'&&<button type="button" onClick={onAttendanceConfirm} className="mt-3 min-h-11 w-full bg-[#c9f34a] px-4 text-sm font-black text-[#17191a]">אישור הגעה בדמו</button>}</div>
              <div className="mt-8 flex flex-col justify-center gap-2 sm:flex-row">
                <button type="button" onClick={() => { onFitReschedule?.(registeredSession.id); setFitConfirmed(false); }} className="min-h-12 border border-white/25 px-5 py-3 text-sm font-bold">שינוי שיעור דמו</button>
                <button type="button" onClick={() => { onFitCancel(registeredSession.id); setFitConfirmed(false); setRegisteredFitSessionId(''); }} className="min-h-12 border border-white/25 px-5 py-3 text-sm font-bold">ביטול הרשמה דמו</button>
                <button type="button" onClick={() => { setFitConfirmed(false); setRegisteredFitSessionId(''); }} className="min-h-12 bg-[#c9f34a] px-5 py-3 text-sm font-black text-[#17191a]">הרשמה לשיעור נוסף</button>
              </div>
            </div>
          </div>
        </section>
      );
    }

    return (
      <section data-industry="fit" data-fit-hydrated={fitHydrated ? 'true' : 'false'} className="overflow-hidden bg-[#17191a] text-[#f3efe4] sm:rounded-2xl">
        <header className="relative min-h-[440px] overflow-hidden sm:min-h-[560px]">
          <div className="absolute inset-0 bg-cover bg-center" style={{ backgroundImage:"linear-gradient(90deg, rgba(20,22,22,0.92) 0%, rgba(20,22,22,0.58) 52%, rgba(20,22,22,0.12) 100%), url('https://images.unsplash.com/photo-1534258936925-c58bed479fcb?auto=format&fit=crop&w=1800&q=88')" }} role="img" aria-label="אימוני כוח מקצועיים בסטודיו מודרני" />
          <a href="https://unsplash.com" target="_blank" rel="noreferrer" className="absolute left-4 top-4 z-10 text-[9px] text-white/70 underline underline-offset-2">צילום: Unsplash</a>
          <div className="relative flex min-h-[440px] flex-col justify-end px-5 pb-9 sm:min-h-[560px] sm:px-10 sm:pb-12">
            <p className="text-[10px] font-black tracking-[0.22em] text-[#c9f34a]">STRENGTH · GROUP STUDIO</p>
            <h2 className="mt-4 max-w-[760px] text-5xl font-black leading-[0.95] sm:text-7xl">{businessName || 'FORMA TRAINING'}</h2>
            <p className="mt-5 max-w-[520px] text-sm leading-7 text-white/82 sm:text-base">אימונים מדויקים, קצב מקצועי וקבוצה קטנה. בחרו את השיעור שמחזיר אתכם קדימה.</p>
            <button type="button" onClick={() => document.getElementById('fit-schedule')?.scrollIntoView({ behavior:'smooth', block:'start' })} className="mt-7 min-h-12 self-start bg-[#c9f34a] px-7 py-3 text-sm font-black text-[#17191a]">לוח האימונים</button>
          </div>
        </header>

        <div className="mx-auto max-w-[1180px] px-4 py-10 sm:px-8 sm:py-16">
          <div className="grid gap-8 lg:grid-cols-[220px_1fr]">
            <aside className="border-b border-white/10 pb-6 lg:border-b-0 lg:border-l lg:pb-0 lg:pl-7"><p className="text-[10px] font-black tracking-[0.18em] text-[#c9f34a]">THE TRAINING EDIT</p><p className="mt-3 text-3xl font-black leading-tight">האימונים שלך, הקצב שלך.</p></aside>
            <div className="grid gap-3 sm:grid-cols-3">
              {dynamicSessions.map((session, index) => (
                <article key={session.id} className="min-h-44 border-t border-white/20 py-5"><p className="text-[10px] font-black tracking-[0.14em] text-[#c9f34a]">0{index+1} · {session.mode}</p><h3 className="mt-3 text-xl font-black">{session.name}</h3><p className="mt-3 text-sm text-white/55">{session.duration} דקות · {formatDemoPrice(session.price)}</p></article>
              ))}
            </div>
          </div>

          <section id="fit-schedule" className="mt-10 border-t border-white/15 pt-8">
            <div className="grid gap-7 lg:grid-cols-[240px_1fr]">
              <aside><p className="text-[10px] font-black tracking-[0.18em] text-[#c9f34a]">WEEKLY SCHEDULE</p><h3 className="mt-3 text-2xl font-black">{formatDate(selectedDate)}</h3><div className="mt-4 text-[#17191a]">{dateControl}</div><p className="mt-4 text-xs leading-6 text-white/55">המקומות מתעדכנים בעת ההרשמה או הביטול.</p></aside>
              <div className="grid gap-3 md:grid-cols-3">
                {dynamicSessions.map((session) => {
                  const registered = fitRegistrations.includes(session.id);
                  const available = session.capacity - session.occupied - (registered ? 1 : 0);
                  const full = available <= 0 && !registered;
                  return (
                    <form key={session.id} onSubmit={(event) => { event.preventDefault(); submitFitRegistration(session); }} className="flex min-h-64 flex-col border border-white/12 bg-[#232626] p-5">
                      <div className="flex items-start justify-between"><span className="border border-[#c9f34a]/40 px-2 py-1 text-[10px] font-black text-[#c9f34a]">{session.mode}</span><time className="text-sm font-black tabular-nums">{session.time}</time></div>
                      <h4 className="mt-5 text-xl font-black">{session.name}</h4>
                      <p className="mt-2 text-xs leading-6 text-white/55">{session.duration} דקות · {formatDemoPrice(session.price)}<br />קיבולת {session.capacity}</p>
                      <div className="mt-auto pt-5"><p className={`text-xs font-bold ${full ? 'text-[#d9a09a]' : 'text-[#c9f34a]'}`}>{registered ? 'נרשמת לשיעור' : full ? 'השיעור מלא' : `${available} מקומות פנויים`}</p>{registered ? <button type="button" onClick={() => { onFitCancel(session.id); setFitConfirmed(false); setRegisteredFitSessionId(''); }} className="mt-3 min-h-11 w-full border border-white/20 px-3 py-2 text-xs font-bold">ביטול הרשמה דמו</button> : full ? <button type="button" onClick={() => onFitWaitlist?.(session)} className="mt-3 min-h-11 w-full border border-[#c9f34a] px-3 py-2 text-sm font-black text-[#c9f34a]">הצטרפות לרשימת המתנה</button> : <button type="submit" data-testid={session.id === 'fit-1' || session.id === 'fit-reformer' ? 'fit-register-reformer' : `fit-register-${session.id}`} className="mt-3 min-h-11 w-full bg-[#c9f34a] px-3 py-2 text-sm font-black text-[#17191a]">הרשמה לשיעור</button>}</div>
                    </form>
                  );
                })}
              </div>
            </div>

            {fitRegistrationError && <p role="alert" className="mt-5 border border-[#d9a09a]/50 px-4 py-3 text-sm text-[#e5b7aa]">{fitRegistrationError}</p>}
            <div className="mt-8 grid gap-3 border-y border-white/12 py-6 sm:grid-cols-2"><label className="grid gap-1.5 text-xs font-bold">שם מתאמן/ת דמו<input required aria-label="שם לקוח דמו" value={customerName} onChange={(event) => setCustomerName(event.target.value)} className="min-h-12 border border-white/15 bg-white/8 px-3 py-3 text-sm text-white" /></label><label className="grid gap-1.5 text-xs font-bold">טלפון דמו<input required aria-label="טלפון דמו" value={customerPhone} dir="ltr" onChange={(event) => setCustomerPhone(event.target.value)} className="min-h-12 border border-white/15 bg-white/8 px-3 py-3 text-left text-sm text-white" /></label></div>
          </section>

          <section className="grid gap-6 border-b border-white/12 py-10 sm:grid-cols-3"><div><p className="text-[10px] font-black text-[#c9f34a]">כתובת</p><p className="mt-2 text-sm leading-6">{businessAddress || 'כתובת הדגמה · תל אביב'}</p></div><div><p className="text-[10px] font-black text-[#c9f34a]">יצירת קשר</p><p className="mt-2 text-sm" dir="ltr">{businessContact || 'demo@fitness.test'}</p></div><div><p className="text-[10px] font-black text-[#c9f34a]">שעות פעילות</p><p className="mt-2 text-sm leading-6">א׳–ה׳ 06:30–21:00 · ו׳ 07:30–13:30 · שבת סגור</p></div></section>
        </div>
      </section>
    );
  }

  if (industry === 'wellness') {
    if (confirmed) {
      return (<section data-industry="wellness" className="overflow-hidden bg-[#f4efe3] px-5 py-12 text-center text-[#365347] sm:rounded-[26px]"><div className="mx-auto max-w-lg"><p className="text-[10px] font-black tracking-[0.24em] text-[#7d9274]">{businessName || 'Sage & Root'} · תכני דמו</p><h2 className="mt-5 text-4xl font-black">פגישת הטיפול נקבעה</h2><p className="mt-5 text-sm leading-8">{selectedService?.name}<br />{formatDate(selectedDate)} · {selectedTime}</p><div className="mt-6 rounded-xl border border-[#d0d7c5] bg-[#fcfaf4] p-4"><p class="text-xs font-bold">אישור נוכחות · דמו</p><p className="mt-1 text-sm font-bold">{attendanceStatus==='confirmed'?'נוכחות אושרה בדמו':attendanceStatus==='awaiting_confirmation'?'ממתין לאישור נוכחות':'לא נוצר'}</p>{attendanceStatus==='awaiting_confirmation'&&<button type="button" onClick={onAttendanceConfirm} className="mt-3 min-h-11 w-full rounded-xl bg-[#5f765f] text-sm font-bold text-white">אישור הגעה בדמו</button>}</div><div className="mt-6 flex flex-col justify-center gap-2 sm:flex-row"><button type="button" onClick={()=>onReschedule?.()} className="min-h-12 rounded-full border border-[#7d9274] px-5 text-sm font-bold">שינוי מועד דמו</button><button type="button" onClick={()=>onCancel?.()} className="min-h-12 rounded-full border border-[#7d9274] px-5 text-sm font-bold">ביטול דמו</button></div></div></section>);
    }
    return (<section data-industry="wellness" className="overflow-hidden bg-[#f4efe3] text-[#365347] sm:rounded-[26px]"><header className="relative min-h-[420px] overflow-hidden sm:min-h-[520px]"><div className="absolute inset-0 bg-cover bg-center" style={{backgroundImage:"linear-gradient(90deg, rgba(49,74,61,0.82), rgba(49,74,61,0.12)), url('https://images.unsplash.com/photo-1544161515-4ab6ce6db874?auto=format&fit=crop&w=1600&q=88')"}} role="img" aria-label="חדר טיפול הוליסטי בדמו" /><div className="relative flex min-h-[420px] flex-col justify-end px-5 pb-9 text-[#fffaf0] sm:min-h-[520px] sm:px-10 sm:pb-12"><p className="text-[10px] font-black tracking-[0.22em] text-[#d7dec8]">HOLISTIC · WELLNESS · DEMO</p><h2 className="mt-4 text-5xl font-black sm:text-7xl">{businessName||'Sage & Root'}</h2><p className="mt-5 max-w-[520px] text-sm leading-7 text-white/85">מרחב רגוע לטיפולי רפואה משלימה והתאמה אישית. תוכן הדמו אינו ייעוץ רפואי.</p></div></header><div className="mx-auto max-w-[1180px] px-4 py-10 sm:px-8"><div className="grid gap-3 sm:grid-cols-2">{services.map((service,index)=><button key={service.id} type="button" aria-pressed={selectedServiceId===service.id} onClick={()=>{setSelectedServiceId(service.id);setSelectedTime('')}} className={`min-h-28 rounded-xl border p-4 text-right ${selectedServiceId===service.id?'border-[#5f765f] bg-[#e8eddf]':'border-[#d0d7c5] bg-[#fcfaf4]'}`}><span className="text-[10px] font-bold text-[#7d9274]">0{index+1} · {service.category}</span><strong className="mt-2 block text-lg">{service.name}</strong><span className="mt-2 block text-xs">{service.duration} דקות · {formatDemoPrice(service.price)}</span></button>)}</div><div className="mt-8 grid gap-5 lg:grid-cols-[1fr_280px]"><div className="rounded-2xl border border-[#d0d7c5] bg-[#fcfaf4] p-5"><div className="grid gap-4 sm:grid-cols-2">{dateControl}{detailsControl}</div><div className="mt-5">{timeControl}</div></div><aside className="h-fit rounded-2xl border border-[#d0d7c5] bg-[#e8eddf] p-5"><p className="text-[10px] font-black text-[#7d9274]">סיכום הטיפול</p><h3 className="mt-3 text-xl font-black">{selectedService?.name}</h3><p className="mt-3 text-xs leading-7">{formatDate(selectedDate)}<br />{selectedTime||'בחרו שעה'} · {selectedService?.duration} דקות<br />{selectedService?formatDemoPrice(selectedService.price):''}</p><button type="button" disabled={!selectedTime} onClick={()=>{if(onBook())setConfirmed(true)}} className="mt-5 min-h-12 w-full rounded-full bg-[#4e6758] text-sm font-bold text-white disabled:opacity-50" data-testid="wellness-confirm">לאישור הטיפול</button></aside></div></div></section>);
  }

  if (industry === 'beauty') {
    if (confirmed) {
      return (
        <section data-industry="beauty" className="overflow-hidden bg-[#f7f2e9] text-[#49382f] sm:rounded-[34px]">
          <div className="mx-auto grid min-h-[560px] max-w-[980px] place-items-center px-5 py-12 sm:px-10">
            <div className="w-full max-w-[620px] text-center">
              <p className="text-[10px] font-bold tracking-[0.24em] text-[#9a7b66]">{businessName || 'Pearl & Bloom'} · דמו</p>
              <h2 className="mt-5 text-4xl font-black leading-tight text-[#3d2d25] sm:text-5xl">המפגש שלך נקבע</h2>
              <p className="mt-5 text-sm leading-8 text-[#75655c]">{selectedService?.name}<br />{formatDate(selectedDate)} · {selectedTime}<br />{selectedService?.duration} דקות · {formatDemoPrice(selectedService?.price || 0)}</p>
              <div className="mt-8 border-y border-[#d9cbb8] py-5 text-xs leading-6 text-[#75655c]">הזמנה זו לדוגמה בלבד. אין תשלום, הודעה או רשומה אמיתית.</div>
              <div className="mt-6 rounded-xl border border-[#d0d7c5] bg-[#fcfaf4] px-4 py-4 text-right"><p className="text-xs font-bold text-[#806858]">אישור נוכחות · דמו</p><p className="mt-1 text-sm font-bold text-[#49382f]">{attendanceStatus==='confirmed'?'נוכחות אושרה בדמו':attendanceStatus==='awaiting_confirmation'?'ממתין לאישור נוכחות':'לא נוצר'}</p>{attendanceStatus==='awaiting_confirmation'&&<button type="button" onClick={onAttendanceConfirm} className="mt-3 min-h-11 w-full rounded-full bg-[#49382f] px-4 text-sm font-bold text-white">אישור הגעה בדמו</button>}</div>
              <div className="mt-6 flex flex-col justify-center gap-2 sm:flex-row"><button type="button" onClick={() => { onReschedule?.(); }} className="min-h-12 rounded-full border border-[#806858] px-5 py-3 text-sm font-bold text-[#806858]">שינוי מועד דמו</button><button type="button" onClick={() => { onCancel?.(); }} className="min-h-12 rounded-full border border-[#806858] px-5 py-3 text-sm font-bold text-[#806858]">ביטול דמו</button><button type="button" onClick={() => setConfirmed(false)} className="min-h-12 rounded-full bg-[#49382f] px-5 py-3 text-sm font-bold text-[#fffaf2]">תכנון פגישה נוספת</button></div>
            </div>
          </div>
        </section>
      );
    }

    return (
      <section data-industry="beauty" className="overflow-hidden bg-[#f7f2e9] text-[#49382f] sm:rounded-[34px]">
        <header className="relative min-h-[420px] overflow-hidden sm:min-h-[520px]">
          <div className="absolute inset-0 bg-cover bg-center" style={{ backgroundImage:"linear-gradient(90deg, rgba(73,56,47,0.72) 0%, rgba(73,56,47,0.25) 58%, rgba(73,56,47,0.04) 100%), url('https://images.unsplash.com/photo-1570172619644-dfd03ed5d881?auto=format&fit=crop&w=1600&q=88')" }} role="img" aria-label="טיפול עור מקצועי בקליניקה בהירה" />
          <div className="relative flex min-h-[420px] flex-col justify-end px-5 pb-9 text-[#fffaf2] sm:min-h-[520px] sm:px-10 sm:pb-12">
            <a href="https://unsplash.com" target="_blank" rel="noreferrer" className="absolute left-4 top-4 text-[9px] text-white/70 underline underline-offset-2">צילום: Unsplash</a>
            <p className="text-[10px] font-bold tracking-[0.24em] text-[#dccdb8]">SKIN · CLINIC · BEAUTY</p>
            <h2 className="mt-4 max-w-[680px] text-5xl font-black leading-[1.02] sm:text-7xl">{businessName || 'Pearl & Bloom'}</h2>
            <p className="mt-5 max-w-[520px] text-sm leading-7 text-white/90 sm:text-base">טיפולי עור בהתאמה אישית, בקצב רגוע ובסטנדרט של דיוק.</p>
            <button type="button" onClick={() => document.getElementById('beauty-treatments')?.scrollIntoView({ behavior:'smooth', block:'start' })} className="mt-7 min-h-12 self-start rounded-full bg-[#f4ede1] px-7 py-3 text-sm font-black text-[#49382f]">קביעת טיפול</button>
          </div>
        </header>

        <div id="beauty-treatments" className="mx-auto max-w-[1180px] px-4 py-10 sm:px-8 sm:py-16">
          <div className="grid gap-8 lg:grid-cols-[220px_1fr]">
            <aside className="lg:border-l lg:border-[#d9cbb8] lg:pl-7"><p className="text-[10px] font-bold tracking-[0.18em] text-[#9a7b66]">THE TREATMENT EDIT</p><p className="mt-3 text-2xl font-black leading-tight text-[#49382f]">בחרו את הטיפול המתאים לכם</p><p className="mt-4 text-xs leading-6 text-[#7d6f64]">משך, מחיר וזמינות מוצגים לפני האישור.</p></aside>
            <div className="grid gap-3 sm:grid-cols-2">
              {services.map((service, index) => {
                const selected = selectedServiceId === service.id;
                return (
                  <button key={service.id} type="button" aria-pressed={selected} onClick={() => { setSelectedServiceId(service.id); setSelectedTime(''); }} className={`group min-h-36 rounded-[22px] border p-5 text-right transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#806858] ${selected ? 'border-[#806858] bg-[#fffdf8] shadow-[0_14px_36px_rgba(73,56,47,0.08)]' : 'border-[#ddd1bf] bg-[#fbf8f1] hover:border-[#b69e85] hover:bg-[#fffdf8]'}`}>
                    <span className="flex items-start justify-between gap-3"><span className="grid size-8 shrink-0 place-items-center rounded-full border border-[#d3c1aa] text-xs font-bold text-[#9a7b66]">{String(index+1).padStart(2,'0')}</span><span className="flex-1"><span className="block text-[10px] font-bold tracking-[0.12em] text-[#9a7b66]">{service.category}</span><strong className="mt-2 block text-lg font-black text-[#49382f]">{service.name}</strong></span><span className="shrink-0 text-base font-black text-[#806858]">{formatDemoPrice(service.price)}</span></span>
                    <span className="mt-5 block border-t border-[#dfd3c1] pt-3 text-xs text-[#7d6f64]">{service.duration} דקות · הדגמה</span>
                  </button>
                );
              })}
            </div>
          </div>

          <section className="mt-12 border-y border-[#d9cbb8] py-8">
            <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_310px]">
              <div className="grid gap-7">
                <div className="grid gap-4 sm:grid-cols-[180px_1fr]"><div>{dateControl}</div><div>{timeControl}</div></div>
                <div className="border-t border-[#dfd3c1] pt-6">{detailsControl}</div>
              </div>
              <aside className="h-fit bg-[#e9dfd0] p-6"><p className="text-[10px] font-bold tracking-[0.16em] text-[#9a7b66]">סיכום הטיפול</p><h3 className="mt-3 text-xl font-black text-[#49382f]">{selectedService?.name}</h3><p className="mt-3 text-xs leading-7 text-[#75665b]">{formatDate(selectedDate)} · {selectedTime || 'בחרו שעה'}<br />{selectedService?.duration} דקות · {selectedService ? formatDemoPrice(selectedService.price) : ''}</p><button type="button" onClick={() => { const booked=onBook(); if (booked === true) setConfirmed(true); }} disabled={!selectedTime} data-testid="beauty-confirm" className="mt-6 min-h-12 w-full rounded-full bg-[#49382f] px-5 py-3 text-sm font-black text-[#fffaf2] disabled:cursor-not-allowed disabled:opacity-40">לאישור הטיפול</button><p className="mt-3 text-center text-[10px] leading-5 text-[#806f62]">דמו בלבד · ללא חיוב או שליחה אמיתית</p></aside>
            </div>
          </section>

          <section className="grid gap-6 border-b border-[#d9cbb8] py-10 sm:grid-cols-3"><div><p className="text-[10px] font-bold text-[#9a7b66]">כתובת</p><p className="mt-2 text-sm leading-6 text-[#49382f]">{businessAddress || 'כתובת הדגמה · תל אביב'}</p></div><div><p className="text-[10px] font-bold text-[#9a7b66]">יצירת קשר</p><p className="mt-2 text-sm text-[#49382f]" dir="ltr">{businessContact || 'demo@beauty.test'}</p></div><div><p className="text-[10px] font-bold text-[#9a7b66]">שעות פעילות</p><p className="mt-2 text-sm leading-6 text-[#49382f]">{formatBeautyHours()}</p></div></section>
        </div>
      </section>
    );
  }

  if (confirmed) {
    return (
      <section data-industry="barber" className="overflow-hidden rounded-[32px] bg-[#f7f1e6] px-5 py-12 text-center text-[#3b2923] sm:px-10">
        <div className="mx-auto max-w-lg">
          <div className="mx-auto grid size-16 place-items-center rounded-full border border-[#b28a65] bg-[#fffdfa] text-2xl text-[#765840]" aria-hidden="true">✓</div>
          <p className="mt-6 text-xs font-bold tracking-[0.18em] text-[#9a7354]">{businessName || 'Studio Luma'} · הדגמה</p>
          <h2 className="mt-3 text-3xl font-black text-[#38231e]">התור נקבע בהצלחה</h2>
          <p className="mt-3 text-sm leading-7 text-[#756257]">{selectedService?.name} · {formatDate(selectedDate)} · {selectedTime}<br />{selectedService?.duration} דקות · {formatDemoPrice(selectedService?.price || 0)}</p>
          <p className="mt-5 rounded-xl border border-[#d9c6b1] bg-[#fffdfa] px-4 py-3 text-xs leading-6 text-[#766158]">הזמנה זו לדוגמה בלבד. לא נשלחה בקשה, הודעה או תשלום.</p>
          <div className="relative isolate z-10 mx-auto mt-4 max-w-[420px] rounded-xl border border-[#d9c6b1] bg-[#fffdfa] px-4 py-4 text-right"><p className="relative z-10 text-xs font-bold text-[#765840]">אישור נוכחות · דמו</p><p className="relative z-10 mt-1 text-sm font-bold text-[#4c2031]">{attendanceStatus==='confirmed'?'נוכחות אושרה בדמו':attendanceStatus==='awaiting_confirmation'?'ממתין לאישור נוכחות':'לא נוצר'}</p>{attendanceStatus==='awaiting_confirmation'&&<button type="button" onClick={onAttendanceConfirm} className="relative z-20 mt-3 min-h-11 w-full rounded-xl bg-[#315145] px-4 text-sm font-bold text-white">אישור הגעה בדמו</button>}</div>
          <div className="mt-6 flex flex-col justify-center gap-2 sm:flex-row"><button type="button" onClick={() => onReschedule?.()} className="min-h-12 rounded-full border border-[#6d513f] px-5 text-sm font-bold text-[#6d513f]">שינוי מועד דמו</button><button type="button" onClick={() => onCancel?.()} className="min-h-12 rounded-full border border-[#6d513f] px-5 text-sm font-bold text-[#6d513f]">ביטול דמו</button><button type="button" onClick={() => setConfirmed(false)} className="min-h-12 rounded-full bg-[#765840] px-5 text-sm font-bold text-white">קביעת תור נוסף</button></div>
        </div>
      </section>
    );
  }

  const shiftDate = (days) => {
    const date = new Date(`${selectedDate}T12:00:00Z`);
    date.setUTCDate(date.getUTCDate() + days);
    const next = date.toISOString().slice(0, 10);
    if (next < todayKey) return;
    setSelectedDate(next);
    setSelectedTime('');
  };

  return (
    <section data-industry="barber" className="overflow-hidden bg-[#f7f1e6] text-[#3b2923] sm:rounded-[32px]">
      <header className="relative min-h-[390px] overflow-hidden sm:min-h-[470px]">
        <div
          className="absolute inset-0 bg-cover bg-center"
          style={{ backgroundImage: "linear-gradient(90deg, rgba(47,35,29,0.78) 0%, rgba(47,35,29,0.38) 54%, rgba(47,35,29,0.08) 100%), url('https://images.unsplash.com/photo-1560066984-138dadb4c035?auto=format&fit=crop&w=1600&q=88')" }}
          role="img"
          aria-label="סטודיו שיער יוקרתי עם כסאות ואביזרים"
        />
        <div className="relative flex min-h-[390px] flex-col justify-end px-5 pb-8 text-white sm:min-h-[470px] sm:px-10 sm:pb-10">
          <p className="mb-3 text-xs font-bold tracking-[0.22em] text-[#dec79f]">HAIR STUDIO · TEL AVIV</p>
          <h2 className="max-w-[620px] text-4xl font-black leading-[1.05] sm:text-6xl">{businessName || 'Studio Luma'}</h2>
          <p className="mt-4 max-w-md text-sm leading-7 text-white/90 sm:text-base">דיוק, תנועה ולבן. טיפוח שיער שנבנה סביב האישיות שלך.</p>
          <button type="button" onClick={() => document.getElementById('hair-services')?.scrollIntoView({ behavior: 'smooth', block: 'start' })} className="mt-6 min-h-12 self-start rounded-full bg-[#f5eddf] px-6 py-3 text-sm font-black text-[#3b2923] shadow-[0_12px_30px_rgba(36,25,20,0.18)]">קביעת תור</button>
        </div>
      </header>

      <div id="hair-services" className="mx-auto max-w-[1120px] px-4 py-10 sm:px-8 sm:py-14">
        <div className="mb-8 flex items-end justify-between gap-4 border-b border-[#dacbb8] pb-5">
          <div><p className="text-xs font-bold tracking-[0.16em] text-[#9a7354]">THE MENU</p><h3 className="mt-2 text-3xl font-black text-[#38231e] sm:text-4xl">מה נעשה היום?</h3></div>
          <p className="hidden text-xs leading-6 text-[#7d6b60] sm:block">בחירה קלה · תוצאות מדויקות</p>
        </div>

        <div className="grid gap-3 md:grid-cols-2">
          {services.map((service, index) => {
            const selected = selectedServiceId === service.id;
            return (
              <button key={service.id} type="button" aria-pressed={selected} onClick={() => { setSelectedServiceId(service.id); setSelectedTime(''); }} className={`group min-h-32 rounded-[20px] border p-5 text-right transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#765840] ${selected ? 'border-[#765840] bg-[#fffdfa] shadow-[0_10px_30px_rgba(76,54,43,0.10)]' : 'border-transparent bg-[#fdfbf7] hover:border-[#d7c7b4] hover:bg-[#fffdfa]'}`}>
                <span className="flex items-start justify-between gap-4"><span className="grid size-8 shrink-0 place-items-center rounded-full border border-[#d6c3ab] text-xs font-bold text-[#9a7354]">{String(index + 1).padStart(2, '0')}</span><span className="min-w-0 flex-1"><span className="block text-xs font-bold text-[#9a7354]">{service.category}</span><strong className="mt-2 block text-lg font-black text-[#38231e]">{service.name}</strong></span><span className="shrink-0 text-base font-black text-[#6d513f]">{formatDemoPrice(service.price)}</span></span>
                <span className="mt-4 block border-t border-[#eadfd0] pt-3 text-xs text-[#7d6b60]">{service.duration} דקות · DEMO</span>
              </button>
            );
          })}
        </div>

        <section className="mt-10 overflow-hidden rounded-[28px] border border-[#dccdb9] bg-[#fffdfa]">
          <div className="grid border-b border-[#eadfd0] sm:grid-cols-3">
            <div className="px-5 py-4 text-xs font-bold text-[#765840]">01 · בחירת טיפול</div>
            <div className="border-y border-[#eadfd0] px-5 py-4 text-xs font-bold text-[#765840] sm:border-x sm:border-y-0">02 · מועד פגישה</div>
            <div className="px-5 py-4 text-xs font-bold text-[#765840]">03 · פרטי לקוח/ה</div>
          </div>
          <div className="grid gap-7 p-5 sm:p-7 lg:grid-cols-[minmax(0,1fr)_290px]">
            <div className="space-y-6">
              <div>
                <div className="mb-3 flex items-center justify-between gap-3"><label className="text-sm font-black text-[#38231e]" htmlFor="hair-date">בחרו תאריך</label><div className="flex gap-2"><button type="button" aria-label="היום הקודם" disabled={selectedDate <= todayKey} onClick={() => shiftDate(-1)} className="grid size-11 place-items-center rounded-full border border-[#d5c2a8] text-[#765840]">←</button><button type="button" aria-label="היום הבא" onClick={() => shiftDate(1)} className="grid size-11 place-items-center rounded-full border border-[#d5c2a8] text-[#765840]">→</button></div></div>
                <input id="hair-date" type="date" aria-label="תאריך" min={todayKey} value={selectedDate} onChange={(event) => { const value=event.target.value; if (!value || value < todayKey) { setSelectedDate(todayKey); setSelectedTime(''); return; } setSelectedDate(value); setSelectedTime(''); }} className="min-h-12 w-full rounded-xl border border-[#d9cbb8] bg-white px-4 py-3 text-sm text-[#38231e]" />
              </div>
              <div>
                <p className="mb-3 text-sm font-black text-[#38231e]">שעות זמינות</p>
                {slots.length ? <div className="grid grid-cols-3 gap-2 sm:grid-cols-5">{slots.map((slot) => <button key={slot} type="button" aria-pressed={selectedTime === slot} onClick={() => setSelectedTime(slot)} className={`min-h-12 rounded-full border px-2 py-2 text-sm font-bold tabular-nums ${selectedTime === slot ? 'border-[#765840] bg-[#765840] text-white' : 'border-[#d9cbb8] bg-[#fffdfa] text-[#5f4c43] hover:border-[#765840]'}`}>{slot}</button>)}</div> : <p role="status" className="rounded-xl border border-dashed border-[#d9cbb8] px-4 py-5 text-center text-sm text-[#756257]">אין שעות פנויות בתאריך זה.</p>}
              </div>
              <div className="border-t border-[#eadfd0] pt-5">{detailsControl}</div>
            </div>

            <aside className="h-fit rounded-[22px] bg-[#ece2d2] p-5">
              <p className="text-xs font-bold text-[#9a7354]">סיכום ההזמנה</p>
              <h4 className="mt-3 text-xl font-black text-[#38231e]">{selectedService?.name}</h4>
              <p className="mt-3 text-xs leading-7 text-[#756257]">{formatDate(selectedDate)}<br />{selectedTime || 'בחרו שעה'} · {selectedService?.duration} דקות<br />{selectedService ? formatDemoPrice(selectedService.price) : ''}</p>
              <button data-testid="hair-confirm" type="button" disabled={!selectedTime} onClick={() => { const booked=onBook(); if (booked === true) setConfirmed(true); }} className="mt-6 min-h-12 w-full rounded-full bg-[#3b2923] px-5 py-3 text-sm font-black text-white disabled:cursor-not-allowed disabled:opacity-40">קביעת תור</button>
              <p className="mt-3 text-center text-[10px] leading-5 text-[#8a796e]">דמו בלבד · לא נשלחת בקשה אמיתית</p>
            </aside>
          </div>
        </section>
      </div>
    </section>
  );
}
