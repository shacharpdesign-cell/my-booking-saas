'use client';

import { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { isValidWeeklyHours } from '../../lib/weeklyHours.mjs';
import IndustryBookingPreview, { FIT_SESSIONS, INDUSTRIES, INDUSTRY_SERVICES, IndustrySelector } from './IndustryBookingPreview.jsx';
import { cancelFitSession, createDemoBusiness, loadDemoBusinesses, registerFitSession, rescheduleFitSession, saveDemoBusinesses } from '../../lib/demoBusinessStore.mjs';
import {
  DEMO_STORAGE_KEY,
  createInitialStudioLumaDemoState,
  getDemoSlots,
  createDemoAppointment,
  applyDemoAppointment,
  cancelDemoAppointment,
  applyDemoCancellation,
  rescheduleDemoAppointment,
  applyDemoReschedule,
} from '../../lib/studioLumaDemo.mjs';

const DEFAULT_DEMO_BUSINESS = {
  id:'studio-luma', name:'Studio Luma', slug:'studio-luma-demo', contact:'owner@studio-luma.test', type:'barber', status:'active', template:'barber',
};

const SEED_DEMO_BUSINESSES = [
  { ...DEFAULT_DEMO_BUSINESS, services:INDUSTRY_SERVICES.barber, weeklyHours:undefined },
  {
    id:'pearl-bloom', name:'Pearl & Bloom', slug:'pearl-bloom-demo', contact:'hello@pearl-bloom.test',
    type:'beauty', status:'active', template:'beauty', address:'רחוב דיזנגוף 88, תל אביב',
    services:INDUSTRY_SERVICES.beauty,
  },
  {
    id:'sage-root', name:'Sage & Root', slug:'sage-root-demo', contact:'hello@sage-root.test',
    type:'wellness', status:'active', template:'wellness', address:'רחוב אלנבי 42, תל אביב',
    services:INDUSTRY_SERVICES.wellness,
  },
  {
    id:'forma-training', name:'Forma Training', slug:'forma-training-demo', contact:'hello@forma-training.test',
    type:'trainer', status:'active', template:'fit', address:'רחוב הירקון 120, תל אביב',
    services:FIT_SESSIONS.map(session => ({ id:session.id, name:session.name, duration:session.duration, price:session.price, category:'קבוצתי' })),
    fitSessions:[
      { id:'fit-1', time:'07:30', capacity:8, occupied:5 },
      { id:'fit-2', time:'12:00', capacity:6, occupied:6 },
      { id:'fit-3', time:'18:30', capacity:12, occupied:4 },
    ],
  },
];

const roleLabels = {
  setup: 'הגדרת העסק',
  customer: 'צד לקוח',
  owner: 'לוח הבעלים',
  conflict: 'בדיקת התנגשויות',
  admin: 'מבט מנהל פלטפורמה',
};

function formatPrice(price) {
  return new Intl.NumberFormat('he-IL', { style: 'currency', currency: 'ILS', maximumFractionDigits: 0 }).format(price);
}

function nextWorkingDateKey(now = new Date()) {
  const date = new Date(now);
  while (date.getUTCDay() === 6) date.setUTCDate(date.getUTCDate() + 1);
  if (date.getUTCDay() === 5) date.setUTCDate(date.getUTCDate() + 2);
  return date.toISOString().slice(0, 10);
}

function formatDate(dateKey) {
  if (!dateKey) return '';
  return new Intl.DateTimeFormat('he-IL', { weekday:'long', day:'numeric', month:'long', timeZone:'UTC' }).format(new Date(`${dateKey}T12:00:00Z`));
}

export default function StudioLumaDemoHub() {
  const [state, setState] = useState(() => {
    if (typeof window === 'undefined') return createInitialStudioLumaDemoState();
    try {
      const saved = window.sessionStorage.getItem(DEMO_STORAGE_KEY);
      return saved ? JSON.parse(saved) : createInitialStudioLumaDemoState();
    } catch {
      return createInitialStudioLumaDemoState();
    }
  });
  const [activeView, setActiveView] = useState('setup');
  const [customerSearch, setCustomerSearch] = useState('');
  const [notificationOpen, setNotificationOpen] = useState(false);
  const [notificationGroup, setNotificationGroup] = useState('all');
  const [notificationType, setNotificationType] = useState('all');
  const [notificationPeriod, setNotificationPeriod] = useState('all');
  const [notificationSearch, setNotificationSearch] = useState('');
  const [freedSlot, setFreedSlot] = useState(null);
  const [salesMode, setSalesMode] = useState(false);
  const [personalizedName, setPersonalizedName] = useState('');
  const [selectedServiceId, setSelectedServiceId] = useState('luma-womens-cut');
  const [selectedDate, setSelectedDate] = useState(() => {
    if (typeof window === 'undefined') return createInitialStudioLumaDemoState().defaultDate;
    try {
      const saved = window.sessionStorage.getItem(DEMO_STORAGE_KEY);
      return saved ? JSON.parse(saved).defaultDate : createInitialStudioLumaDemoState().defaultDate;
    } catch {
      return createInitialStudioLumaDemoState().defaultDate;
    }
  });
  const [customerName, setCustomerName] = useState('לקוח/ה דמו');
  const [customerPhone, setCustomerPhone] = useState('0500000000');
  const [message, setMessage] = useState('');
  const [guided, setGuided] = useState(true);
  const [selectedIndustry, setSelectedIndustry] = useState('barber');
  const [industrySelections, setIndustrySelections] = useState({
    barber: { serviceId: 'barber-cut', date: createInitialStudioLumaDemoState().defaultDate, time: '' },
    beauty: { serviceId: 'beauty-facial', date: createInitialStudioLumaDemoState().defaultDate, time: '' },
    fit: { serviceId: '', date: createInitialStudioLumaDemoState().defaultDate, time: '' },
    wellness: { serviceId:'wellness-acupuncture', date:createInitialStudioLumaDemoState().defaultDate, time:'' },
  });
  const [fitRegistrationsByBusiness, setFitRegistrationsByBusiness] = useState({});
  const [growthDemand, setGrowthDemand] = useState([
    { id:'demand-1', customerName:'נועה ברק', phone:'0501111111', serviceName:'תספורת ועיצוב', preference:'WhatsApp', status:'open' },
    { id:'demand-2', customerName:'מאיה לוי', phone:'0522222222', serviceName:'ניקוי עמוק לפנים', preference:'WhatsApp', status:'open' },
  ]);
  const [growthOfferAccepted, setGrowthOfferAccepted] = useState(false);
  const [whatsappMessage, setWhatsappMessage] = useState('שלום נועה, נפתח מקום מתאים במיוחד עבורך. רוצה לאשר את ההזמנה?');
  const [demoAttendanceStatus, setDemoAttendanceStatus] = useState('not_requested');
  useEffect(() => {
    try {
      const saved = JSON.parse(window.sessionStorage.getItem('my-booking-demo-fit-registrations-v1') || '{}');
      if (saved && typeof saved === 'object') queueMicrotask(() => setFitRegistrationsByBusiness(saved));
    } catch {}
  }, []);
  const [demoBusinesses, setDemoBusinesses] = useState(SEED_DEMO_BUSINESSES);
  const [activeDemoBusinessId, setActiveDemoBusinessId] = useState('studio-luma');
  const [demoBusinessesLoaded, setDemoBusinessesLoaded] = useState(false);
  const fitRegistrations = fitRegistrationsByBusiness[activeDemoBusinessId] || [];
  const [createBusinessOpen, setCreateBusinessOpen] = useState(false);
  const [newBusiness, setNewBusiness] = useState({ name:'', slug:'', contact:'', type:'barber', address:'', template:'barber', beautyServiceOneName:'ניקוי עמוק לפנים', beautyServiceOneDuration:'60', beautyServiceOnePrice:'360', beautyServiceTwoName:'טיפול לחות וזוהר', beautyServiceTwoDuration:'50', beautyServiceTwoPrice:'320' });
  const [createBusinessError, setCreateBusinessError] = useState('');

  useEffect(() => {
    try {
      const saved = loadDemoBusinesses(SEED_DEMO_BUSINESSES[0]);
      queueMicrotask(() => {
        setDemoBusinesses(saved.length === 1 && saved[0]?.id === 'studio-luma' ? SEED_DEMO_BUSINESSES : saved);
        setActiveDemoBusinessId(saved[0]?.id || 'studio-luma');
        setDemoBusinessesLoaded(true);
      });
    } catch {
      queueMicrotask(() => setDemoBusinessesLoaded(true));
    }
  }, []);

  useEffect(() => {
    if (demoBusinessesLoaded) saveDemoBusinesses(demoBusinesses);
  }, [demoBusinesses, demoBusinessesLoaded]);

  useEffect(() => {
    const syncFromUrl = () => {
      try {
        const params = new URLSearchParams(window.location.search);
        if (params.get('sales') === '1') {
          const industry = params.get('industry');
          const view = params.get('view');
          const name = params.get('name')?.trim().slice(0, 120) || '';
          setSalesMode(true);
          if (['barber', 'beauty', 'fit', 'wellness'].includes(industry)) {
            setSelectedIndustry(industry);
            setIndustrySelections(current => ({
              ...current,
              [industry]: { ...current[industry], date: nextWorkingDateKey(), time: '' },
            }));
            const selectedSeed = SEED_DEMO_BUSINESSES.find(seed => seed.template === industry);
            if (selectedSeed) setActiveDemoBusinessId(selectedSeed.id);
          }
          setPersonalizedName(name);
          if (industry === 'barber' && view === 'owner') {
            setState(current => {
              const exists = current.appointments.some(appointment => appointment.id === 'demo-scheduled-barber-1');
              if (exists) return current;
              const seededDate = current.defaultDate;
              return { ...current, appointments: [{ id:'demo-scheduled-barber-1', industry:'barber', demoBusinessId:'studio-luma', date:seededDate, time:'09:00', startMinutes:540, endMinutes:600, customerName:'לקוח דמו', serviceId:'luma-womens-cut', serviceName:'תספורת נשים', duration:60, price:180, status:'scheduled', reference:'LM-1000' }, ...current.appointments] };
            });
          }
          if (['customer', 'owner', 'growth'].includes(view)) setActiveView(view === 'growth' ? 'owner' : view);
        } else {
          setSalesMode(false);
        }
      } catch {}
    };
    syncFromUrl();
    window.addEventListener('popstate', syncFromUrl);
    return () => window.removeEventListener('popstate', syncFromUrl);
  }, []);

  useEffect(() => {
    if (!salesMode || !demoBusinessesLoaded) return;
    const selectedSeed = SEED_DEMO_BUSINESSES.find(seed => seed.template === selectedIndustry);
    if (selectedSeed) {
      queueMicrotask(() => {
        setActiveDemoBusinessId(selectedSeed.id);
        setIndustrySelections(current => ({
          ...current,
          [selectedIndustry]: {
            ...current[selectedIndustry],
            date: nextWorkingDateKey(),
            serviceId: selectedSeed.services?.[0]?.id || current[selectedIndustry].serviceId,
            time: '',
          },
        }));
      });
    }
  }, [salesMode, demoBusinessesLoaded, selectedIndustry]);

  useEffect(() => {
    if (new URLSearchParams(window.location.search).get('sales') === '1') return;
    try {
      const saved = window.sessionStorage.getItem('my-booking-studio-luma-industry-v1');
      if (['barber', 'beauty', 'fit', 'wellness'].includes(saved)) {
        queueMicrotask(() => setSelectedIndustry(saved));
      }
    } catch {}
  }, []);

  useEffect(() => {
    try { sessionStorage.setItem('my-booking-studio-luma-industry-v1', selectedIndustry); } catch {}
  }, [selectedIndustry]);

  useEffect(() => {
    try { sessionStorage.setItem(DEMO_STORAGE_KEY, JSON.stringify(state)); } catch {}
  }, [state]);

  useEffect(() => {
    try { sessionStorage.setItem('my-booking-demo-fit-registrations-v1', JSON.stringify(fitRegistrationsByBusiness)); } catch {}
  }, [fitRegistrationsByBusiness]);

  useEffect(() => {
    try {
      const saved = JSON.parse(sessionStorage.getItem('my-booking-demo-growth-v1') || '{}');
      if (Array.isArray(saved.growthDemand)) queueMicrotask(() => setGrowthDemand(saved.growthDemand));
      if (typeof saved.growthOfferAccepted === 'boolean') queueMicrotask(() => setGrowthOfferAccepted(saved.growthOfferAccepted));
    } catch {}
  }, []);

  useEffect(() => {
    try { sessionStorage.setItem('my-booking-demo-growth-v1', JSON.stringify({ growthDemand, growthOfferAccepted })); } catch {}
  }, [growthDemand, growthOfferAccepted]);

  const slots = useMemo(() => getDemoSlots(state, selectedDate, selectedServiceId), [state, selectedDate, selectedServiceId]);
  const activeDemoBusiness = demoBusinesses.find((business) => business.id === activeDemoBusinessId) || demoBusinesses[0];
  const [salesWorkingDate, setSalesWorkingDate] = useState(() => nextWorkingDateKey());
  const activeIndustryServices = selectedIndustry === 'fit'
    ? (activeDemoBusiness?.template === 'fit' && activeDemoBusiness.services?.length
      ? activeDemoBusiness.services
      : FIT_SESSIONS.map((session) => ({ id:session.id, name:session.name, duration:session.duration, price:session.price, category:session.mode })))
    : (activeDemoBusiness?.template === selectedIndustry && activeDemoBusiness.services?.length
      ? activeDemoBusiness.services
      : INDUSTRY_SERVICES[selectedIndustry] || []);
  const activeAppointments = state.appointments.filter((item) => item.status === 'scheduled' && (item.industry || 'barber') === selectedIndustry && (item.demoBusinessId || 'studio-luma') === activeDemoBusinessId);
  const demoScheduleInvalid = !isValidWeeklyHours(state.business.weeklyHours);

  function resetDemo() {
    const fresh = createInitialStudioLumaDemoState();
    setState(fresh);
    setSelectedDate(fresh.defaultDate);
    setSelectedServiceId('luma-womens-cut');
    setCustomerName('לקוח/ה דמו');
    setCustomerPhone('0500000000');
    setSelectedIndustry('barber');
    setIndustrySelections({
      barber: { serviceId: 'barber-cut', date: fresh.defaultDate, time: '' },
      beauty: { serviceId: 'beauty-facial', date: fresh.defaultDate, time: '' },
      fit: { serviceId: '', date: fresh.defaultDate, time: '' },
      wellness: { serviceId:'wellness-acupuncture', date:fresh.defaultDate, time:'' },
    });
    setFitRegistrationsByBusiness({});
    setDemoBusinesses(SEED_DEMO_BUSINESSES);
    setActiveDemoBusinessId('studio-luma');
    setCreateBusinessOpen(false);
    setNewBusiness({ name:'', slug:'', contact:'', type:'barber', address:'', template:'barber', beautyServiceOneName:'ניקוי עמוק לפנים', beautyServiceOneDuration:'60', beautyServiceOnePrice:'360', beautyServiceTwoName:'טיפול לחות וזוהר', beautyServiceTwoDuration:'50', beautyServiceTwoPrice:'320' });
    setCreateBusinessError('');
    setGrowthOfferAccepted(false);
    setGrowthDemand([
      { id:'demand-1', customerName:'נועה ברק', phone:'0501111111', serviceName:'תספורת ועיצוב', preference:'WhatsApp', status:'open' },
      { id:'demand-2', customerName:'מאיה לוי', phone:'0522222222', serviceName:'ניקוי עמוק לפנים', preference:'WhatsApp', status:'open' },
    ]);
    setPersonalizedName('');
    setDemoAttendanceStatus('not_requested');
    setSalesMode(false);
    setMessage('ההדגמה אופסה למצב ההתחלתי.');
  }

  function updateService(id, field, value) {
    setState((current) => ({
      ...current,
      services: current.services.map((service) => service.id === id
        ? { ...service, [field]: field === 'name' ? value : Number(value) }
        : service),
    }));
  }

  function updateHours(day, field, value) {
    setState((current) => {
      const existing = current.business.weeklyHours[day] || {};
      const intervals = existing.intervals?.length ? existing.intervals : [{ start: existing.start || '09:00', end: existing.end || '17:00' }];
      return {
        ...current,
        business: {
          ...current.business,
          weeklyHours: {
            ...current.business.weeklyHours,
            [day]: {
              ...existing,
              [field]: value,
              ...(field === 'is_open' && value === true ? { intervals } : {}),
            },
          },
        },
      };
    });
  }

  function updateDemoInterval(day, index, field, value) {
    setState((current) => {
      const existing = current.business.weeklyHours[day];
      const intervals = existing.intervals?.length ? existing.intervals : [{ start: existing.start || '09:00', end: existing.end || '17:00' }];
      return {
        ...current,
        business: { ...current.business, weeklyHours: { ...current.business.weeklyHours, [day]: { ...existing, intervals: intervals.map((interval, intervalIndex) => intervalIndex === index ? { ...interval, [field]: value } : interval) } } },
      };
    });
  }

  function addDemoInterval(day) {
    setState((current) => {
      const existing = current.business.weeklyHours[day];
      const intervals = existing.intervals?.length ? existing.intervals : [{ start: existing.start || '09:00', end: existing.end || '17:00' }];
      const lastEnd = intervals.at(-1)?.end || '09:00';
      const [hour, minute] = lastEnd.split(':').map(Number);
      const start = `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
      const end = `${String(Math.min(hour + 1, 23)).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
      return { ...current, business: { ...current.business, weeklyHours: { ...current.business.weeklyHours, [day]: { ...existing, is_open: true, intervals: [...intervals, { start, end }] } } } };
    });
  }

  function removeDemoInterval(day, index) {
    setState((current) => {
      const existing = current.business.weeklyHours[day];
      const intervals = (existing.intervals || []).filter((_, intervalIndex) => intervalIndex !== index);
      return { ...current, business: { ...current.business, weeklyHours: { ...current.business.weeklyHours, [day]: { ...existing, intervals, is_open: intervals.length > 0 } } } };
    });
  }

  function submitDemoBusiness(event) {
    event.preventDefault();
    setCreateBusinessError('');
    const beautyServices = newBusiness.type === 'beauty'
      ? [
          { id:'beauty-custom-1', name:newBusiness.beautyServiceOneName, duration:Number(newBusiness.beautyServiceOneDuration), price:Number(newBusiness.beautyServiceOnePrice), category:'טיפול עור' },
          { id:'beauty-custom-2', name:newBusiness.beautyServiceTwoName, duration:Number(newBusiness.beautyServiceTwoDuration), price:Number(newBusiness.beautyServiceTwoPrice), category:'הידרציה' },
        ]
      : null;
    const result = createDemoBusiness({ ...newBusiness, services:beautyServices });
    if (!result.ok) {
      setCreateBusinessError(result.code === 'INVALID_NAME' ? 'יש להזין שם עסק בן 2 עד 120 תווים.' : result.code === 'INVALID_SLUG' ? 'כתובת העמוד חייבת להיות באנגלית קטנה, אותיות ומספרים ומקפים.' : result.code === 'INVALID_CONTACT' ? 'יש להזין פרטי קשר תקינים.' : 'יש לבחור סוג עסק תקין.');
      return;
    }
    if (demoBusinesses.some((business) => business.slug === result.business.slug)) {
      setCreateBusinessError('כתובת העמוד כבר תפוסה בעסק דמו אחר.');
      return;
    }
    const business = { ...result.business, address:newBusiness.address };
    setDemoBusinesses((current) => [...current, business]);
    setActiveDemoBusinessId(business.id);
    setSelectedIndustry(business.template);
    setIndustrySelections((current) => ({ ...current, [business.template]:{ ...current[business.template], serviceId:business.services[0]?.id || current[business.template].serviceId, time:'' } }));
    setCreateBusinessOpen(false);
    setNewBusiness({ name:'', slug:'', contact:'', type:'barber', address:'', template:'barber', beautyServiceOneName:'ניקוי עמוק לפנים', beautyServiceOneDuration:'60', beautyServiceOnePrice:'360', beautyServiceTwoName:'טיפול לחות וזוהר', beautyServiceTwoDuration:'50', beautyServiceTwoPrice:'320' });
    setMessage(`העסק הדמו "${business.name}" נוצר ונשמר בדפדפן.`);
  }

  function rescheduleDemo(appointmentId) {
    const appointment = state.appointments.find((item) => item.id === appointmentId);
    if (!appointment) return;
    const rescheduleState = { ...state, services:activeIndustryServices, business:{ ...state.business, industry:selectedIndustry } };
    const alternative = getDemoSlots(rescheduleState, appointment.date, appointment.serviceId).find((slot) => slot !== appointment.time);
    if (!alternative) { setMessage('אין מועד חלופי זמין בדמו.'); return; }
    const result = rescheduleDemoAppointment(rescheduleState, appointmentId, appointment.date, alternative);
    if (!result.ok) { setMessage(result.code === 'SLOT_CONFLICT' ? 'המועד החלופי כבר תפוס בדמו.' : 'לא ניתן לשנות את המועד בדמו.'); return; }
    setState((current) => applyDemoReschedule(current, result));
    setMessage(`המועד שונה ל-${alternative} בהדגמה.`);
  }

  function cancelDemo(appointmentId) {
    const result = cancelDemoAppointment(state, appointmentId);
    if (!result.ok) {
      setMessage('לא ניתן לבטל תור זה בהדגמה.');
      return;
    }
    setState((current) => applyDemoCancellation(current, appointmentId));
    const appointment = state.appointments.find((item) => item.id === appointmentId);
    if (appointment) setFreedSlot({ date:appointment.date,time:appointment.time,serviceName:appointment.serviceName });
    setMessage('התור בוטל והזמן חזר להיות זמין בהדגמה.');
  }

  const guidedSteps = [
    ['setup', '1. הגדרת העסק'],
    ['customer', '2. הזמנה ללקוח'],
    ['owner', '3. לוח הבעלים'],
    ['conflict', '4. התנגשות וזמינות'],
    ['admin', '5. מבט מנהל'],
  ];

  return (
    <main dir="rtl" className="min-h-svh bg-[#f7f2ee] text-[#38252b]">
      <div className="mx-auto max-w-[1180px] px-4 py-5 sm:px-7 sm:py-8">
        <header className="mb-5 flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4 sm:p-5">
          <div className="flex items-center gap-3">
            <div className="grid size-12 place-items-center rounded-full bg-[#5a2439] text-sm font-bold text-white">MB</div>
            <div>
              <p className="text-xs font-bold text-[#856b70]">{personalizedName || activeDemoBusiness?.name || 'MyBooking'}</p>
              <h1 className="text-xl font-bold text-[#512135]">הדגמת המערכת</h1>
            </div>
          </div>
          <div className="flex flex-wrap gap-2">
            {salesMode && <>
              <a href="https://wa.me/972545810415?text=%D0%94%D0%91%D0%94" target="_blank" rel="noopener noreferrer" aria-label="לתיאום הדגמה אישית ב-WhatsApp" className="grid min-h-11 place-items-center rounded-lg bg-[#25D366] px-3 py-2 text-xs font-black text-[#12331f]">WhatsApp</a>
              <Link href="/sales" className="rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-xs font-semibold text-[#603143]">חזרה לעמוד הראשי</Link>
              <button type="button" onClick={() => setActiveView('owner')} className="rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-xs font-semibold text-[#603143]">לוח הבעלים</button>
              <button type="button" onClick={() => setActiveView('customer')} className="rounded-lg bg-[#5a2439] px-3 py-2 text-xs font-semibold text-white">חוויית לקוח</button>
            </>}
            {!salesMode && <button type="button" onClick={() => setGuided((value) => !value)} className="rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-xs font-semibold text-[#603143]">{guided ? 'מצב חופשי' : 'מצב מודרך'}</button>}
            {!salesMode && <button type="button" onClick={resetDemo} className="rounded-lg border border-[#dfcfc5] bg-[#fffdfa] px-3 py-2 text-xs font-semibold text-[#603143]">איפוס הדגמה</button>}
          </div>
        </header>

        {!salesMode && guided && (
          <nav aria-label="שלבי ההדגמה" className="mb-5 grid grid-cols-2 gap-2 sm:grid-cols-5">
            {guidedSteps.map(([id, label]) => (
              <button key={id} type="button" onClick={() => setActiveView(id)} className={`rounded-xl border px-3 py-3 text-xs font-semibold ${activeView === id ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#eadbd2] bg-white text-[#684150]'}`}>
                {label}
              </button>
            ))}
          </nav>
        )}

        {!salesMode && !guided && (
          <nav className="mb-5 flex flex-wrap gap-2">
            {Object.entries(roleLabels).map(([id, label]) => (
              <button key={id} type="button" onClick={() => setActiveView(id)} className={`rounded-lg px-3 py-2 text-xs font-semibold ${activeView === id ? 'bg-[#5a2439] text-white' : 'border border-[#eadbd2] bg-white text-[#684150]'}`}>
                {label}
              </button>
            ))}
          </nav>
        )}

        {message && <div role="status" className="mb-5 rounded-xl border border-[#d9c9b4] bg-[#fffaf2] px-4 py-3 text-sm text-[#664e42]">{message}</div>}

        {activeView === 'customers' && (
          <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5">
            <div className="flex items-center justify-between gap-3"><h2 className="text-xl font-black text-[#4c2031]">לקוחות</h2><button type="button" onClick={()=>setActiveView('owner')} className="rounded-lg border px-3 py-2 text-xs font-bold">חזרה ללוח הבעלים</button></div>
            <label className="mt-4 block text-xs font-bold">חיפוש לקוח<input aria-label="חיפוש לקוח" value={customerSearch} onChange={(event)=>setCustomerSearch(event.target.value)} className="mt-1 min-h-12 w-full rounded-xl border px-3" /></label>
            <div className="mt-4 grid gap-2"><button type="button" className="rounded-xl border p-4 text-right text-sm font-bold">לקוח {customerSearch||'דמו'} · פרופיל לקוח</button><button type="button" onClick={()=>setActiveView('owner')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">הזדמנויות לצמיחה</button></div>
          </section>
        )}

        {activeView === 'setup' && (
          <>
            <IndustrySelector selectedIndustry={selectedIndustry} onSelect={setSelectedIndustry} />
          <section className="grid gap-5 lg:grid-cols-[1fr_320px]">
            <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5">
              <p className="text-xs font-bold text-[#8a7165]">הגדרת הדגמה</p>
              <h2 className="mt-1 text-2xl font-bold text-[#4c2031]">Studio Luma</h2>
              <div className="mt-5 space-y-3">
                {state.services.map((service) => (
                  <div key={service.id} className="grid gap-3 rounded-xl border border-[#eadbd2] p-3 sm:grid-cols-[1fr_110px_110px]">
                    <input aria-label="שם השירות" value={service.name} onChange={(event) => updateService(service.id, 'name', event.target.value)} className="rounded-lg border border-[#dfcfc5] px-3 py-2 text-sm" />
                    <label className="grid gap-1 text-xs">משך (דקות)<input type="number" min="10" max="180" value={service.duration} onChange={(event) => updateService(service.id, 'duration', event.target.value)} className="rounded-lg border border-[#dfcfc5] px-3 py-2 text-sm" /></label>
                    <label className="grid gap-1 text-xs">מחיר ₪<input type="number" min="0" value={service.price} onChange={(event) => updateService(service.id, 'price', event.target.value)} className="rounded-lg border border-[#dfcfc5] px-3 py-2 text-sm" /></label>
                  </div>
                ))}
              </div>
            </div>
            <aside className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5">
              <h2 className="font-bold text-[#4c2031]">שעות פעילות</h2>
              <p className="mt-1 text-xs leading-5 text-[#8b777a]">ניתן להוסיף כמה טווחים ליום. ההפסקה ביניהם אינה זמינה לתורים.</p>
              <div className="mt-4 space-y-3">
                {['0','1','2','3','4','5','6'].map((day) => {
                  const setting = state.business.weeklyHours[day];
                  const intervals = setting.intervals?.length ? setting.intervals : [{ start: setting.start, end: setting.end }];
                  return (
                    <div key={day} className="rounded-lg border border-[#eadbd2] p-2 text-xs">
                      <label className="flex items-center gap-2 font-bold"><input aria-label={`יום ${day}`} type="checkbox" checked={setting.is_open} onChange={(event) => updateHours(day, 'is_open', event.target.checked)} /><span>{['ראשון','שני','שלישי','רביעי','חמישי','שישי','שבת'][Number(day)]}</span></label>
                      {setting.is_open && <div className="mt-2 space-y-2">{intervals.map((interval, index) => (
                        <div key={index} className="grid grid-cols-[70px_70px_42px] gap-1">
                          <input aria-label={`יום ${day}: פתיחה ${index + 1}`} type="time" value={interval.start} onChange={(event) => updateDemoInterval(day, index, 'start', event.target.value)} />
                          <input aria-label={`יום ${day}: סגירה ${index + 1}`} type="time" value={interval.end} onChange={(event) => updateDemoInterval(day, index, 'end', event.target.value)} />
                          <button type="button" aria-label={`יום ${day}: מחיקת טווח ${index + 1}`} onClick={() => removeDemoInterval(day, index)} className="rounded border border-red-200 text-red-700">מחק</button>
                        </div>
                      ))}<button type="button" onClick={() => addDemoInterval(day)} className="rounded border border-[#dfcfc5] px-2 py-1">הוספת טווח</button></div>}
                    </div>
                  );
                })}
              </div>
              {demoScheduleInvalid && <p role="alert" className="mt-4 rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-xs text-red-700">טווחי השעות אינם תקינים: בדקו סדר כרונולוגי, חפיפה וקיום סוף אחרי התחלה.</p>}
              <p className="mt-4 rounded-lg bg-[#f7efe3] px-3 py-2 text-xs text-[#674f45]">מדיניות ביטול: 24 שעות · מרווח: 30 דקות</p>
              <a href="/studio-luma-demo" target="_blank" rel="noreferrer" className="mt-4 block rounded-lg border border-[#dfcfc5] px-3 py-2 text-center text-xs font-bold text-[#603143]">פתיחת עמוד ההזמנות</a>
            </aside>
          </section>
          </>
        )}

        {activeView === 'customer' && (
          <> 
            {selectedIndustry === 'fit' && salesMode && (
              <div className="mb-4 flex flex-wrap items-end gap-2 rounded-xl border border-[#eadbd2] bg-[#232626] p-3 text-white">
                <button type="button" aria-label="היום הקודם" onClick={() => setSalesWorkingDate((current) => { const date = new Date(`${current}T12:00:00Z`); date.setUTCDate(date.getUTCDate()-1); const previous = date.toISOString().slice(0,10); return previous >= nextWorkingDateKey() ? previous : nextWorkingDateKey(); })} className="min-h-11 rounded-lg border border-white/20 px-3 text-sm">היום הקודם</button>
                <label className="grid gap-1 text-xs font-bold">תאריך<input aria-label="תאריך" type="date" value={salesWorkingDate} onChange={(event) => { if (event.target.value >= nextWorkingDateKey()) setSalesWorkingDate(event.target.value); }} className="min-h-11 rounded-lg border border-white/20 bg-[#232626] px-3 text-white" /></label>
                <button type="button" aria-label="היום הבא" onClick={() => setSalesWorkingDate((current) => { const date = new Date(`${current}T12:00:00Z`); date.setUTCDate(date.getUTCDate()+1); return date.toISOString().slice(0,10); })} className="min-h-11 rounded-lg border border-white/20 px-3 text-sm">היום הבא</button>
              </div>
            )}
            {!salesMode && <IndustrySelector selectedIndustry={selectedIndustry} onSelect={setSelectedIndustry} />}
            <IndustryBookingPreview
              key={`${activeDemoBusinessId}-${selectedIndustry}`}
              industry={selectedIndustry}
              businessName={personalizedName || activeDemoBusiness?.name}
              businessContact={activeDemoBusiness?.contact}
              businessAddress={activeDemoBusiness?.address}
              businessHours={activeDemoBusiness?.weeklyHours}
              services={activeIndustryServices}
              selectedServiceId={industrySelections[selectedIndustry].serviceId}
              setSelectedServiceId={(serviceId) => setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], serviceId, time: '' } }))}
              selectedDate={salesMode ? salesWorkingDate : industrySelections[selectedIndustry].date}
              setSelectedDate={(date) => { if (salesMode) { const todayKey = nextWorkingDateKey(); if (date >= todayKey) setSalesWorkingDate(date); } else setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], date, time: '' } })); }}
              selectedTime={industrySelections[selectedIndustry].time}
              setSelectedTime={(time) => setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], time } }))}
              slots={getDemoSlots({ ...state, business: { ...state.business, industry: selectedIndustry }, services: activeIndustryServices }, industrySelections[selectedIndustry].date, industrySelections[selectedIndustry].serviceId)}
              customerName={customerName}
              setCustomerName={setCustomerName}
              customerPhone={customerPhone}
              setCustomerPhone={setCustomerPhone}
              attendanceStatus={demoAttendanceStatus}
              onAttendanceConfirm={() => setDemoAttendanceStatus('confirmed')}
              formatDate={formatDate}
              onBook={() => {
                if (selectedIndustry === 'fit') return;
                const selection = industrySelections[selectedIndustry];
                const industryState = { ...state, business: { ...state.business, industry: selectedIndustry }, services: activeIndustryServices, appointments: state.appointments.filter((appointment) => appointment.industry === selectedIndustry) };
                const result = createDemoAppointment(industryState, { industry: selectedIndustry, serviceId: selection.serviceId, dateKey: selection.date, time: selection.time, customerName, customerPhone }, `LM-${state.nextReference}`);
                if (!result.ok) { setMessage(result.code === 'SLOT_CONFLICT' ? 'השעה כבר תפוסה בהדגמה. בחרו שעה אחרת.' : 'לא ניתן לקבוע תור בהגדרות הנוכחיות.'); return false; }
                result.appointment.industry = selectedIndustry;
                result.appointment.demoBusinessId = activeDemoBusinessId;
                setState((current) => applyDemoAppointment(current, result));
                setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], time: '' } }));
                setDemoAttendanceStatus('awaiting_confirmation');
                setMessage(`ההזמנה הדמו נוצרה: ${result.appointment.reference}`);
                return true;
              }}
              fitRegistrations={fitRegistrations}
              fitSessions={activeDemoBusiness?.fitSessions}
              onFitRegister={(sessionId, customerName, customerPhone) => {
                const sessions = activeDemoBusiness?.fitSessions?.length ? activeDemoBusiness.fitSessions : FIT_SESSIONS;
                const session = sessions.find((item) => item.id === sessionId);
                const result = registerFitSession(fitRegistrationsByBusiness, activeDemoBusinessId, session, customerName, customerPhone);
                if (!result.ok) {
                  setMessage(result.code === 'CAPACITY_FULL' ? 'השיעור מלא. לא נרשמתם.' : result.code === 'DUPLICATE_REGISTRATION' ? 'אתם כבר רשומים לשיעור זה.' : 'יש להזין שם בן לפחות שני תווים וטלפון תקין.');
                  return false;
                }
                setFitRegistrationsByBusiness(result.registrationsByBusiness);
                setDemoAttendanceStatus('awaiting_confirmation');
                try { window.sessionStorage.setItem('my-booking-demo-fit-registrations-v1', JSON.stringify(result.registrationsByBusiness)); } catch {}
                setMessage('נרשמתם לשיעור הדמו. המקום התפנה רק לביטול דמו.');
                return true;
              }}
              onDemand={(request) => {
                setGrowthDemand(current => [{ id:`demand-${Date.now()}`, customerName:request.customerName, phone:request.phone, serviceName:request.serviceName, preference:'WhatsApp', status:'open' }, ...current]);
                setMessage('בקשת לקוח דמו נשמרה והופיעה בדשבורד הבעלים.');
              }}
              onReschedule={() => {
                const appointment = activeAppointments[0];
                if (appointment) rescheduleDemo(appointment.id);
              }}
              onCancel={() => {
                const appointment = activeAppointments[0];
                if (appointment) { cancelDemo(appointment.id); setDemoAttendanceStatus('cancelled'); }
              }}
              onFitCancel={(sessionId) => { const result=cancelFitSession(fitRegistrationsByBusiness,activeDemoBusinessId,sessionId); if(!result.ok){setMessage('הרשמה זו אינה פעילה.'); return;} setFitRegistrationsByBusiness(result.registrationsByBusiness); try{window.sessionStorage.setItem('my-booking-demo-fit-registrations-v1',JSON.stringify(result.registrationsByBusiness));}catch{} setMessage('הרשמת הדמו בוטלה והמקום חזר להיות זמין.'); setGrowthDemand(current => [{ id:`capacity-${Date.now()}`, customerName:'לקוח פוטנציאלי בדמו', phone:'0500000000', serviceName:'שיעור עם מקום פנוי', preference:'WhatsApp', status:'open' }, ...current]); }}
              onFitReschedule={(sessionId) => { const registered=fitRegistrationsByBusiness[activeDemoBusinessId] || []; const sessions=activeDemoBusiness?.fitSessions || FIT_SESSIONS; const target=sessions.find((session)=>session.id!==sessionId && !registered.includes(session.id) && session.occupied<session.capacity); if(!target){setMessage('אין שיעור חלופי פנוי בדמו.'); return;} const result=rescheduleFitSession(fitRegistrationsByBusiness,activeDemoBusinessId,sessionId,target); if(!result.ok){setMessage(result.code==='CAPACITY_FULL'?'השיעור החלופי מלא.':'לא ניתן לשנות את ההרשמה.'); return;} setFitRegistrationsByBusiness(result.registrationsByBusiness); try{window.sessionStorage.setItem('my-booking-demo-fit-registrations-v1',JSON.stringify(result.registrationsByBusiness));}catch{} setMessage(`ההרשמה שונתה ל-${target.time} בהדגמה.`); }}
            />
          </>
        )}

        {activeView === 'owner' && (
          <section className="space-y-5">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 className="text-xl font-black text-[#4c2031]">מרכז הבעלים</h2>
              <p className="text-xs text-[#806d70]">{selectedIndustry==='barber'?'ניהול Studio Luma':`ניהול ${personalizedName || activeDemoBusiness?.name || 'העסק'}`} · הדגמה</p>
              <details className="w-full rounded-xl border border-[#eadbd2] bg-white p-3 sm:w-auto"><summary className="cursor-pointer text-sm font-bold">ניווט ניהול</summary><div className="mt-2 flex flex-wrap gap-2"><button type="button" onClick={()=>setActiveView('customers')} className="rounded-lg border px-3 py-2 text-xs font-bold">לקוחות</button></div></details>
              {selectedIndustry==='fit' && <p className="mt-2 text-sm font-bold text-[#315145]">לוח שיעורים יומי · מקומות פנויים ומלאים</p>}
              <button type="button" onClick={()=>setActiveView('owner')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">יומן</button>
              <button type="button" onClick={()=>setMessage('הזדמנויות לצמיחה בדמו')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">הזדמנויות לצמיחה</button>
              <button type="button" onClick={()=>setMessage('תצוגת שבוע בדמו')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">שבוע</button>
              <button type="button" onClick={()=>setMessage('היום הקודם בדמו')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">היום הקודם</button>
              <label className="text-xs font-bold">תאריך יומן<input aria-label="תאריך יומן" type="date" value={selectedDate} onChange={(event)=>{if(event.target.value>=nextWorkingDateKey())setSelectedDate(event.target.value)}} className="mt-1 min-h-11 rounded-xl border px-3" /></label>
              <button type="button" onClick={()=>setActiveView('customers')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">לקוחות</button>
              {selectedIndustry === 'fit' && <button type="button" onClick={()=>setMessage('כיתות FIT בדמו')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">כיתות FIT</button>}
              <button type="button" onClick={()=>setMessage('תור ידני בדמו')} className="min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">תור ידני</button>
              <button type="button" aria-pressed={notificationOpen} onClick={() => setNotificationOpen((open) => !open)} className="min-h-11 rounded-xl border border-[#dfcfc5] bg-white px-4 text-sm font-bold text-[#603143]">התראות</button>
            </div>
            {notificationOpen && (
              <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4">
                <h3 className="text-lg font-black text-[#4c2031]">מרכז התראות</h3>
                <div className="mt-3 grid gap-2 sm:grid-cols-2">
                  <label className="text-xs font-bold">סינון קבוצה<select aria-label="סינון קבוצה" value={notificationGroup} onChange={(event) => setNotificationGroup(event.target.value)} className="mt-1 min-h-11 w-full rounded-lg border px-3"><option value="all">הכול</option><option value="attention">דורש תשומת לב</option></select></label>
                  <label className="text-xs font-bold">סינון סוג התראה<select aria-label="סינון סוג התראה" value={notificationType} onChange={(event) => setNotificationType(event.target.value)} className="mt-1 min-h-11 w-full rounded-lg border px-3"><option value="all">הכול</option><option value="new_booking">הזמנה חדשה</option></select></label>
                  <label className="text-xs font-bold">סינון תקופה<select aria-label="סינון תקופה" value={notificationPeriod} onChange={(event) => setNotificationPeriod(event.target.value)} className="mt-1 min-h-11 w-full rounded-lg border px-3"><option value="all">הכול</option><option value="today">היום</option></select></label>
                  <label className="text-xs font-bold">חיפוש התראות<input aria-label="חיפוש התראות" value={notificationSearch} onChange={(event) => setNotificationSearch(event.target.value)} className="mt-1 min-h-11 w-full rounded-lg border px-3" /></label>
                </div>
                <div className="mt-3 flex gap-2"><button type="button" onClick={() => { setNotificationGroup('all'); setNotificationType('all'); setNotificationPeriod('all'); setNotificationSearch(''); }} className="min-h-11 rounded-lg border px-3 text-xs font-bold">ניקוי מסננים</button><button type="button" onClick={() => setMessage('כל ההתראות סומנו כנקראו בדמו')} className="min-h-11 rounded-lg bg-[#315145] px-3 text-xs font-bold text-white">סימון הכול כנקרא</button></div>
                <p className="mt-3 text-xs text-[#806d70]">הזמנה חדשה · 2 לא נקראו בדמו</p>
              </section>
            )}
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">תורים / שיעורים פעילים</p><p className="mt-2 text-3xl font-black">{selectedIndustry === 'fit' ? fitRegistrations.length : activeAppointments.length}</p></div>
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">ביטולים בדמו</p><p className="mt-2 text-3xl font-black">{state.appointments.filter(item=>item.status==='cancelled').length}</p></div>
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">בקשות שלא מולאו</p><p className="mt-2 text-3xl font-black">{growthDemand.filter(item=>item.status==='open').length}</p></div>
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">המרה בדמו</p><p className="mt-2 text-3xl font-black">{growthOfferAccepted ? '1' : '0'}</p></div>
            </div>
            <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4">
              <p className="text-xs font-bold text-[#755f64]">מרכז התראות · הדגמה</p>
              <p className="mt-1 text-xs font-bold text-[#755f64]">התראות הבעלים</p>
              <p className="mt-1 text-sm text-[#4c2031]">הזמנה נוצרה · תזכורת מתוזמנת · אישור נוכחות: {demoAttendanceStatus==='confirmed'?'נוכחות אושרה בדמו':demoAttendanceStatus==='awaiting_confirmation'?'ממתין לאישור נוכחות':'לא נוצר'}</p>
              {selectedIndustry==='fit' && <p className="mt-3 text-sm font-bold text-[#315145]">לוח שיעורים יומי · מקומות פנויים ומלאים</p>}
              <p className="mt-2 text-xs text-[#806d70]">כל ההודעות והשליחות בדמו בלבד; אין ספק חיצוני פעיל.</p>
            </section>
            <section role="region" aria-label="כרטיס מקום שהתפנה" className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <p className="text-xs font-bold text-[#987a64]">Smart Fill · הדגמה</p>
                  <h2 className="mt-1 text-xl font-black text-[#4c2031]">מקום שהתפנה</h2>
                  {freedSlot && <p className="mt-2 text-sm font-bold text-[#315145]">{freedSlot.date} · {freedSlot.time} · {freedSlot.serviceName}</p>}
                  <p className="mt-2 text-sm leading-6 text-[#78666a]">המלצה: ללקוח {growthDemand.find(item=>item.status==='open')?.customerName || 'נועה ברק'} שרשם בקשה לשירות דומה.</p>
                </div>
                <span className="rounded-full bg-[#edf2e9] px-3 py-1 text-[10px] font-bold text-[#59704c]">מוכן לפעולה</span>
              </div>
              <section className="mt-4">
                <h3 className="text-xs font-bold">מפת תפוסה שבועית</h3>
                <div className="mt-2 grid grid-cols-7 gap-1">
                  {[
                    ['ראשון',2],['שני',5],['שלישי',7],['רביעי',4],['חמישי',8],['שישי',3],['שבת',0],
                  ].map(([day,count]) => (
                    <div key={day} className={`rounded-md p-2 text-center text-[10px] ${count>=8?'bg-[#315145] text-white':count>=4?'bg-[#d7e2d4] text-[#315145]':'bg-[#f4eee7] text-[#806d70]'}`}>
                      <p>{day}</p><p className="mt-1 font-bold">{count}</p>
                    </div>
                  ))}
                </div>
              </section>
              <label className="mt-4 block text-xs font-bold">הודעת WhatsApp לעריכה
                <textarea value={whatsappMessage} onChange={event=>setWhatsappMessage(event.target.value)} className="mt-2 min-h-24 w-full rounded-xl border border-[#dfcfc5] p-3 text-sm leading-6" />
              </label>
              <div className="mt-3 flex flex-wrap gap-2">
                <button type="button" onClick={()=>setGrowthOfferAccepted(true)} className="min-h-11 rounded-xl bg-[#5a2439] px-4 py-2 text-sm font-bold text-white">אישור בעלים להצעה</button>
                <button type="button" onClick={()=>setGrowthOfferAccepted(true)} className="min-h-11 rounded-xl border border-[#cdbdad] px-4 py-2 text-sm font-bold text-[#603143]">דמו: לקוח אישר הצעה</button>
                <button type="button" onClick={()=>setGrowthDemand(current=>current.map(item=>item.status==='open'?{...item,status:'fulfilled'}:item))} className="min-h-11 rounded-xl border border-[#cdbdad] px-4 py-2 text-sm font-bold text-[#603143]">עדכון הבקשה כטופלה</button>
              </div>
              {growthOfferAccepted && <><p role="status" className="mt-3 rounded-lg border border-[#d9e5d8] bg-[#f5f8f2] p-3 text-xs text-[#48634b]">הזדמנות Smart Growth הושלמה בדמו</p><p role="status" className="mt-2 text-xs text-[#48634b]">הלקוח אישר בדמו. התור, הקיבולת ומדדי ההמרה התעדכנו בהדגמה בלבד.</p></>}
              <section className="mt-4 rounded-lg border border-[#eadbd2] p-3">
                <h3 className="text-xs font-bold">פעולות אחרונות</h3>
                <ul className="mt-2 space-y-1 text-xs text-[#78666a]">
                  <li>{growthOfferAccepted ? 'הצעה דמו אושרה' : 'המלצה נוצרה לנועה ברק'}</li>
                  <li>תצוגת הודעת WhatsApp מוכנה לבדיקה</li>
                </ul>
              </section>
            </section>
            <div className="grid gap-5 lg:grid-cols-[1fr_300px]">
            <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><p className="text-xs font-bold text-[#8a7165]">DEMO OWNER</p><h2 className="mt-1 text-xl font-bold">{personalizedName || activeDemoBusiness?.name || INDUSTRIES.find((item) => item.id === selectedIndustry)?.businessName || 'Studio Luma'}</h2>{selectedIndustry === 'fit' ? <div className="mt-5 space-y-3">{fitRegistrations.length === 0 ? <p className="rounded-xl border border-dashed border-[#d9c8bd] px-4 py-8 text-center text-sm text-[#755f64]">אין הרשמות פעילות בהדגמה.</p> : FIT_SESSIONS.filter((session) => fitRegistrations.includes(session.id)).map((session) => <article key={session.id} className="rounded-xl border border-[#eadbd2] p-4"><p className="font-bold text-[#4c2031]">{session.name}</p><p className="mt-1 text-sm text-[#755f64]">{session.time} · {session.duration} דקות · קיבולת {session.capacity}</p><button type="button" onClick={() => { setFitRegistrationsByBusiness((current) => ({ ...current, [activeDemoBusinessId]:(current[activeDemoBusinessId] || []).filter((id) => id !== session.id) })); setMessage('הרשמת הדמו בוטלה והמקום חזר להיות זמין.'); }} className="mt-3 rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#803f4a]">ביטול הרשמה דמו</button></article>)}</div> : <div className="mt-5 space-y-3">{activeAppointments.length === 0 ? <p className="rounded-xl border border-dashed border-[#d9c8bd] px-4 py-8 text-center text-sm text-[#755f64]">אין תורים פעילים בהדגמה.</p> : activeAppointments.map((appointment) => <article key={appointment.id} className="grid gap-3 rounded-xl border border-[#eadbd2] p-4 sm:grid-cols-[1fr_auto]"><div><p className="font-bold text-[#4c2031]">{appointment.customerName}</p><p className="mt-1 text-xs font-bold text-[#4c2031]">{appointment.time}</p><p className="mt-1 text-sm text-[#755f64]">{formatDate(appointment.date)} · {appointment.time}</p><p className="mt-1 text-xs text-[#987d72]">{appointment.serviceName} · מתוזמן · {appointment.duration} דקות · {formatPrice(appointment.price)}</p><p className="mt-2 text-xs font-bold text-[#59704c]">{appointment.reference}</p></div><div className="flex flex-wrap gap-2"><button type="button" onClick={() => rescheduleDemo(appointment.id)} className="self-start rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#684150]">שינוי מועד דמו</button><button type="button" onClick={() => { cancelDemo(appointment.id); setDemoAttendanceStatus('cancelled'); }} className="self-start rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#803f4a]">ביטול דמו</button><button type="button" onClick={() => { cancelDemo(appointment.id); setDemoAttendanceStatus('cancelled'); }} className="self-start rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#803f4a]">ביטול</button></div></article>)}</div>}</div>
            <aside className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><h2 className="font-bold">הגדרות העסק</h2><p className="mt-3 text-sm">{personalizedName || state.business.name}</p><p className="mt-1 text-sm text-[#755f64]">/{state.business.slug}</p><p className="mt-4 text-xs">{state.services.length} שירותים · מדיניות ביטול {state.business.cancellationNoticeHours} שעות</p><button type="button" onClick={() => setActiveView('setup')} className="mt-4 w-full rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold">עריכת הגדרות הדגמה</button></aside>
            </div>
          </section>
        )}

        {activeView === 'conflict' && (
          <section className="grid gap-5 lg:grid-cols-2">
            <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><h2 className="text-xl font-bold">בדיקת התנגשות</h2><p className="mt-2 text-sm text-[#755f64]">בחרו תאריך ושירות, נסו להוסיף תור באותה שעה ואז חזרו ללוח הבעלים.</p><div className="mt-5 grid gap-3"><select value={selectedServiceId} onChange={(event) => setSelectedServiceId(event.target.value)} className="rounded-lg border border-[#dfcfc5] px-3 py-3">{state.services.map((service) => <option key={service.id} value={service.id}>{service.name}</option>)}</select><input type="date" value={selectedDate} min={new Date().toISOString().slice(0,10)} onChange={(event) => setSelectedDate(event.target.value)} className="rounded-lg border border-[#dfcfc5] px-3 py-3" /><button type="button" onClick={() => setActiveView('customer')} className="rounded-lg bg-[#5a2439] px-4 py-3 text-sm font-bold text-white">חזרה להזמנה</button></div></div>
            <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><h2 className="text-xl font-bold">תוצאות הדגמה</h2><ul className="mt-4 space-y-2 text-sm"><li>תורים פעילים: {activeAppointments.length}</li><li>תורים מבוטלים: {state.appointments.filter((item) => item.status === 'cancelled').length}</li><li>שעות פנויות לשירות הנבחר: {slots.length}</li></ul><p className="mt-4 rounded-lg border border-[#d8c5b5] bg-[#f7efe3] px-3 py-3 text-xs">השלמת תור בולטת נדרשת מתוך מנוע הדגמה; לא נשלחת בקשה ל-Supabase.</p></div>
          </section>
        )}

        {activeView === 'admin' && (
          <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5">
            <div className="flex flex-wrap items-end justify-between gap-3"><div><p className="text-xs font-bold text-[#8a7165]">DEMO PLATFORM ADMIN</p><h2 className="mt-1 text-xl font-bold">עסקים בדמו</h2></div><button type="button" onClick={() => setCreateBusinessOpen((value) => !value)} className="min-h-11 rounded-xl bg-[#5a2439] px-4 py-2 text-sm font-bold text-white">הוספת עסק דמו</button></div>
            {createBusinessOpen && (
              <form onSubmit={submitDemoBusiness} className="mt-5 grid gap-3 rounded-2xl border border-[#eadbd2] bg-[#faf6f2] p-4 sm:grid-cols-2">
                <label className="grid gap-1 text-xs font-semibold">שם העסק<input required maxLength={120} value={newBusiness.name} onChange={(event) => setNewBusiness((current) => ({ ...current, name:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label>
                <label className="grid gap-1 text-xs font-semibold">כתובת לעמוד העסק<input required maxLength={63} dir="ltr" value={newBusiness.slug} onChange={(event) => setNewBusiness((current) => ({ ...current, slug:event.target.value.toLowerCase().replace(/[^a-z0-9-]/g,'') }))} className="min-h-11 rounded-xl border px-3 text-left" /></label>
                <label className="grid gap-1 text-xs font-semibold">פרטי קשר<input type="email" required value={newBusiness.contact} onChange={(event) => setNewBusiness((current) => ({ ...current, contact:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label>
                <label className="grid gap-1 text-xs font-semibold">כתובת פיזית<input value={newBusiness.address} onChange={(event) => setNewBusiness((current) => ({ ...current, address:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label>
                <label className="grid gap-1 text-xs font-semibold">סוג העסק<select value={newBusiness.type} onChange={(event) => { const type=event.target.value; setNewBusiness((current) => ({ ...current, type, template:type==='beauty'?'beauty':type==='trainer'?'fit':type==='wellness'?'wellness':'barber' })); }} className="min-h-11 rounded-xl border px-3"><option value="barber">ספרות / מספרה</option><option value="beauty">ביוטי / קוסמטיקה</option><option value="trainer">סטודיו פיטנס קבוצתי</option><option value="wellness">רפואה משלימה / הוליסטיקה</option></select></label>
                <label className="grid gap-1 text-xs font-semibold">עיצוב<select value={newBusiness.template} onChange={(event) => setNewBusiness((current) => ({ ...current, template:event.target.value }))} className="min-h-11 rounded-xl border px-3"><option value="barber">Atelier Hair</option><option value="beauty">Pearl Beauty</option><option value="fit">Forma Training</option><option value="wellness">Sage & Root</option></select></label>
                {newBusiness.type === 'beauty' && <><label className="grid gap-1 text-xs font-semibold">טיפול Beauty 1<input value={newBusiness.beautyServiceOneName} onChange={(event) => setNewBusiness((current) => ({ ...current, beautyServiceOneName:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label><label className="grid gap-1 text-xs font-semibold">משך הטיפול 1 (דקות)<input type="number" min="10" value={newBusiness.beautyServiceOneDuration} onChange={(event) => setNewBusiness((current) => ({ ...current, beautyServiceOneDuration:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label><label className="grid gap-1 text-xs font-semibold">מחיר הטיפול 1 (₪)<input type="number" min="0" value={newBusiness.beautyServiceOnePrice} onChange={(event) => setNewBusiness((current) => ({ ...current, beautyServiceOnePrice:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label><label className="grid gap-1 text-xs font-semibold">טיפול Beauty 2<input value={newBusiness.beautyServiceTwoName} onChange={(event) => setNewBusiness((current) => ({ ...current, beautyServiceTwoName:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label><label className="grid gap-1 text-xs font-semibold">משך הטיפול 2 (דקות)<input type="number" min="10" value={newBusiness.beautyServiceTwoDuration} onChange={(event) => setNewBusiness((current) => ({ ...current, beautyServiceTwoDuration:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label><label className="grid gap-1 text-xs font-semibold">מחיר הטיפול 2 (₪)<input type="number" min="0" value={newBusiness.beautyServiceTwoPrice} onChange={(event) => setNewBusiness((current) => ({ ...current, beautyServiceTwoPrice:event.target.value }))} className="min-h-11 rounded-xl border px-3" /></label></>}
                {createBusinessError && <p role="alert" className="sm:col-span-2 rounded-xl border border-[#e7c8c3] bg-[#fff5f2] px-3 py-2 text-sm text-[#843e47]">{createBusinessError}</p>}
                <button type="submit" className="sm:col-span-2 min-h-12 rounded-xl bg-[#5a2439] px-4 py-3 text-sm font-bold text-white">יצירת העסק השמור בדמו</button>
              </form>
            )}
            <div className="mt-5 grid gap-3 md:grid-cols-2">{demoBusinesses.map((business) => (
              <article key={business.id} className={`rounded-2xl border p-4 ${activeDemoBusinessId === business.id ? 'border-[#5a2439] bg-[#f8efea]' : 'border-[#eadbd2] bg-white'}`}>
                <div className="flex items-start justify-between gap-3"><div><p className="text-xs font-bold text-[#8a7165]">DEMO · {business.type}</p><h3 className="mt-1 text-lg font-bold text-[#4c2031]">{business.name}</h3><p className="mt-1 text-xs text-[#755f64]" dir="ltr">/{business.slug}</p></div><span className="rounded-full bg-[#edf2e9] px-2 py-1 text-[10px] font-bold text-[#59704c]">פעיל בדמו</span></div>
                <div className="mt-4 flex flex-wrap gap-2"><button type="button" onClick={() => { setActiveDemoBusinessId(business.id); setSelectedIndustry(business.template); setIndustrySelections((current) => ({ ...current, [business.template]:{ ...current[business.template], serviceId:business.services[0]?.id || current[business.template].serviceId, time:'' } })); setActiveView('owner'); }} className="min-h-11 rounded-lg border border-[#d9c8bd] px-3 py-2 text-xs font-bold">לוח הבעלים</button><button type="button" onClick={() => { setActiveDemoBusinessId(business.id); setSelectedIndustry(business.template); setIndustrySelections((current) => ({ ...current, [business.template]:{ ...current[business.template], serviceId:business.services[0]?.id || current[business.template].serviceId, time:'' } })); setActiveView('customer'); }} className="min-h-11 rounded-lg bg-[#5a2439] px-3 py-2 text-xs font-bold text-white">עמוד לקוח</button></div>
              </article>
            ))}</div>
            <p className="mt-5 rounded-xl border border-[#eadbd2] px-4 py-3 text-sm text-[#755f64]">מבט דמו בלבד. עסקים, תורים והרשמות בדמו נשמרים בדפדפן ונפרדים זה מזה. אין הזמנות אמיתיות או שינוי רשומות פלטפורמה.</p>
          </section>
        )}
      </div>
    </main>
  );
}
