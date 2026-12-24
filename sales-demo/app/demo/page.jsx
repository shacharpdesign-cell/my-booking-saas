'use client';

import { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { isValidWeeklyHours } from '../../lib/weeklyHours.mjs';
import IndustryBookingPreview, { FIT_SESSIONS, INDUSTRIES, INDUSTRY_SERVICES, IndustrySelector } from './IndustryBookingPreview.jsx';
import { getBrandTemplates } from '../../lib/brandTemplates.mjs';
import { appendSyntheticNotification, calculateSyntheticMetrics, enrichSeedBusinesses } from '../../lib/syntheticData.mjs';
import OwnerManagement from './OwnerManagement.jsx';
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

const DEMO_RESET_NOW = new Date('2026-12-21T12:00:00Z');

const SEED_DEMO_BUSINESSES = enrichSeedBusinesses([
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
], DEMO_RESET_NOW);

const FICTIONAL_NAMES = {
  barber:'Atelier North',
  beauty:'Pearl & Bloom',
  wellness:'Sage & Root',
  fit:'Forma Training',
};

const PLACEHOLDER_BUSINESS_NAMES = /^(Industry Review|Beauty Review|Barber Review|Wellness Review|Fitness Review)$/i;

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
  const [demoTemplateId, setDemoTemplateId] = useState('terra');
  const [createBusinessError, setCreateBusinessError] = useState('');

  useEffect(() => {
    try {
      const saved = loadDemoBusinesses(SEED_DEMO_BUSINESSES[0]);
      const params = new URLSearchParams(window.location.search);
      const urlIndustry = params.get('industry');
      const urlSeed = ['barber','beauty','fit','wellness'].includes(urlIndustry)
        ? SEED_DEMO_BUSINESSES.find(seed => seed.template === urlIndustry)
        : null;
      queueMicrotask(() => {
        setDemoBusinesses(saved.length === 1 && saved[0]?.id === 'studio-luma' ? SEED_DEMO_BUSINESSES : enrichSeedBusinesses(saved, DEMO_RESET_NOW).map((business) => business.syntheticData ? business : business));
        setActiveDemoBusinessId(urlSeed?.id || saved[0]?.id || 'studio-luma');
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
          const normalizedName = name && !PLACEHOLDER_BUSINESS_NAMES.test(name) ? name : (industry ? FICTIONAL_NAMES[industry] || '' : '');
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
          setPersonalizedName(normalizedName);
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
  const salesWorkingDate = industrySelections[selectedIndustry].date;
  const activeIndustryServices = selectedIndustry === 'fit'
    ? (activeDemoBusiness?.template === 'fit' && activeDemoBusiness.services?.length
      ? activeDemoBusiness.services
      : FIT_SESSIONS.map((session) => ({ id:session.id, name:session.name, duration:session.duration, price:session.price, category:session.mode })))
    : (activeDemoBusiness?.template === selectedIndustry && activeDemoBusiness.services?.length
      ? activeDemoBusiness.services
      : INDUSTRY_SERVICES[selectedIndustry] || []);
  const activeAppointments = state.appointments.filter((item) => item.status === 'scheduled' && (item.industry || 'barber') === selectedIndustry && (item.demoBusinessId || 'studio-luma') === activeDemoBusinessId);
  const activeSyntheticMetrics = activeDemoBusiness?.syntheticData ? calculateSyntheticMetrics(activeDemoBusiness) : null;
  const demoScheduleInvalid = !isValidWeeklyHours(state.business.weeklyHours);

  function updateActiveSynthetic(mutator) {
    setDemoBusinesses((current) => current.map((business) => {
      if (business.id !== activeDemoBusinessId || !business.syntheticData) return business;
      return mutator(business);
    }));
  }

  function resetDemo() {
    const fresh = createInitialStudioLumaDemoState();
    setState(fresh);
    setSelectedDate(fresh.defaultDate);
    setSelectedServiceId('luma-womens-cut');
    setCustomerName('לקוח/ה דמו');
    setCustomerPhone('0500000000');
    const preservedIndustry = selectedIndustry;
    setSelectedIndustry(preservedIndustry);
    setIndustrySelections({
      barber: { serviceId: 'barber-cut', date: fresh.defaultDate, time: '' },
      beauty: { serviceId: 'beauty-facial', date: fresh.defaultDate, time: '' },
      fit: { serviceId: '', date: fresh.defaultDate, time: '' },
      wellness: { serviceId:'wellness-acupuncture', date:fresh.defaultDate, time:'' },
    });
    setFitRegistrationsByBusiness({});
    setDemoBusinesses(SEED_DEMO_BUSINESSES);
    setActiveDemoBusinessId(SEED_DEMO_BUSINESSES.find((business) => business.template === preservedIndustry)?.id || 'studio-luma');
    setCreateBusinessOpen(false);
    setNewBusiness({ name:'', slug:'', contact:'', type:'barber', address:'', template:'barber', beautyServiceOneName:'ניקוי עמוק לפנים', beautyServiceOneDuration:'60', beautyServiceOnePrice:'360', beautyServiceTwoName:'טיפול לחות וזוהר', beautyServiceTwoDuration:'50', beautyServiceTwoPrice:'320' });
    setCreateBusinessError('');
    setGrowthOfferAccepted(false);
    setGrowthDemand([
      { id:'demand-1', customerName:'נועה ברק', phone:'0501111111', serviceName:'תספורת ועיצוב', preference:'WhatsApp', status:'open' },
      { id:'demand-2', customerName:'מאיה לוי', phone:'0522222222', serviceName:'ניקוי עמוק לפנים', preference:'WhatsApp', status:'open' },
    ]);
    setDemoAttendanceStatus('not_requested');
    setSalesMode(false);
    setMessage('ההדגמה אופסה למצב ההתחלתי.');
  }

  useEffect(() => {
    window.__MYBOOKING_RESET_DEMO__ = resetDemo;
    return () => { delete window.__MYBOOKING_RESET_DEMO__; };
  });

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
    updateActiveSynthetic((business) => appendSyntheticNotification(business,{id:`reschedule-${appointmentId}`,type:'reschedule',title:'התור נדחה מועד',detail:appointment.customerName,customerName:appointment.customerName,recordId:appointmentId,createdAt:new Date().toISOString(),priority:'medium',actionStatus:'open'}));
    updateActiveSynthetic((business) => ({ ...business, syntheticData:{ ...business.syntheticData, appointments:business.syntheticData.appointments.map((item) => item.id === appointmentId ? { ...item, date:result.dateKey, time:alternative, startMinutes:result.startMinutes, endMinutes:result.endMinutes, status:'rescheduled' } : item), actionHistory:[`תור נדחה מועד בדמו`, ...business.syntheticData.actionHistory].slice(0,20) } }));
    setMessage(`המועד שונה ל-${alternative} בהדגמה.`);
  }

  function cancelDemo(appointmentId) {
    const result = cancelDemoAppointment(state, appointmentId);
    if (!result.ok) {
      setMessage('לא ניתן לבטל תור זה בהדגמה.');
      return;
    }
    setState((current) => applyDemoCancellation(current, appointmentId));
    updateActiveSynthetic((business) => appendSyntheticNotification(business,{id:`cancellation-${appointmentId}`,type:'cancellation',title:'תור בוטל',detail:state.appointments.find((item)=>item.id===appointmentId)?.customerName||'לקוח דמו',customerName:state.appointments.find((item)=>item.id===appointmentId)?.customerName||'לקוח דמו',recordId:appointmentId,createdAt:new Date().toISOString(),priority:'high',actionStatus:'open'}));
    updateActiveSynthetic((business) => ({ ...business, syntheticData:{ ...business.syntheticData, appointments:business.syntheticData.appointments.map((item) => item.id === appointmentId ? { ...item, status:'cancelled', attendance:'not_requested' } : item), actionHistory:[`תור בוטל בדמו`, ...business.syntheticData.actionHistory].slice(0,20) } }));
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
          <div className="hidden w-full gap-2 sm:flex sm:w-auto">
            {salesMode && <a href="https://wa.me/972545810415" target="_blank" rel="noopener noreferrer" aria-label="לתיאום הדגמה אישית ב-WhatsApp" className="grid min-h-11 flex-1 place-items-center rounded-lg bg-[#25D366] px-3 py-2 text-xs font-black text-[#12331f] sm:flex-none">צרו איתי קשר</a>}
            {salesMode && <>
              <Link href="/sales" className="min-h-11 flex-1 rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-center text-xs font-semibold text-[#603143] sm:flex-none">לעמוד הראשי</Link>
              <button type="button" onClick={() => setActiveView('owner')} className={`min-h-11 flex-1 rounded-lg border px-3 py-2 text-xs font-semibold sm:flex-none ${activeView==='owner'?'border-[#5a2439] bg-[#5a2439] text-white':'border-[#dfcfc5] bg-white text-[#603143]'}`}>לוח הבעלים</button>
              <button type="button" onClick={() => setActiveView('customer')} className={`min-h-11 flex-1 rounded-lg border px-3 py-2 text-xs font-semibold sm:flex-none ${activeView==='customer'?'border-[#315145] bg-[#315145] text-white':'border-[#5a2439] bg-white text-[#603143]'}`}>חוויית לקוח</button>
            </>}
            {!salesMode && <button type="button" onClick={() => setGuided((value) => !value)} className="rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-xs font-semibold text-[#603143]">{guided ? 'מצב חופשי' : 'מצב מודרך'}</button>}
          </div>
          <div className="flex w-full items-center gap-2 sm:hidden">
            <div className="grid min-h-11 flex-1 grid-cols-2 gap-1 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-1" aria-label="בחירת חוויית הדגמה">
              <button type="button" aria-pressed={activeView==='owner'} onClick={() => setActiveView('owner')} className={`min-h-9 rounded-lg text-xs font-bold ${activeView==='owner'?'bg-[#5a2439] text-white':'text-[#603143]'}`}>לוח הבעלים</button>
              <button type="button" aria-pressed={activeView==='customer'} onClick={() => setActiveView('customer')} className={`min-h-9 rounded-lg text-xs font-bold ${activeView==='customer'?'bg-[#315145] text-white':'text-[#603143]'}`}>חוויית לקוח</button>
            </div>
            {salesMode && <a href="https://wa.me/972545810415" target="_blank" rel="noopener noreferrer" aria-label="יצירת קשר ב-WhatsApp" className="grid size-11 shrink-0 place-items-center rounded-xl bg-[#25D366] text-xs font-black text-[#12331f]">צור קשר</a>}
            <details className="relative shrink-0 sm:hidden">
              <summary aria-label="אפשרויות נוספות" className="grid size-11 cursor-pointer place-items-center rounded-xl border border-[#dfcfc5] bg-[#fffdfa] text-lg font-black text-[#603143]">•••</summary>
              <div className="absolute left-0 top-[48px] z-30 w-44 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-2 shadow-lg">
                {salesMode && <Link href="/sales" className="block min-h-11 rounded-lg px-3 py-3 text-xs font-bold text-[#603143]">לעמוד הראשי</Link>}
              </div>
            </details>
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
            {['barber','beauty'].includes(selectedIndustry) && <section className="mb-5 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4" aria-label="תבניות עיצוב"><p className="text-xs font-bold text-[#856b70]">תבנית המותג</p><div className="mt-3 grid grid-cols-3 gap-2">{getBrandTemplates(selectedIndustry).map(template=>{const active=demoTemplateId===template.id||(selectedIndustry==='beauty'&&!['luxury','soft','natural'].includes(demoTemplateId))||(selectedIndustry==='barber'&&!['terra','noir','lavender'].includes(demoTemplateId));return <button key={template.id} type="button" aria-pressed={active} onClick={()=>setDemoTemplateId(template.id)} className={`overflow-hidden rounded-xl border text-right ${active?'border-[#5a2439] ring-2 ring-[#5a2439]/15':'border-[#eadbd2]'}`}><div className="h-20 p-2" style={{background:template.colors.background}}><div className="h-full rounded-lg p-2" style={{background:template.colors.surface,color:template.colors.ink,borderRadius:template.layout==='soft'?'14px':'4px'}}><span className="block text-[9px] font-bold">{personalizedName||activeDemoBusiness?.name}</span><span className="mt-2 block h-2 w-12 rounded-full" style={{background:template.colors.accent}} /></div></div><strong className="block p-2 text-xs">{template.name}</strong></button>;})}</div></section>}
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
              setSelectedDate={(date) => setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], date, time: '' } }))}
              selectedTime={industrySelections[selectedIndustry].time}
              setSelectedTime={(time) => setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], time } }))}
              slots={getDemoSlots({ ...state, business: { ...state.business, industry: selectedIndustry }, services: activeIndustryServices }, salesWorkingDate, industrySelections[selectedIndustry].serviceId)}
              customerName={customerName}
              setCustomerName={setCustomerName}
              customerPhone={customerPhone}
              setCustomerPhone={setCustomerPhone}
              formatDate={formatDate}
              attendanceStatus={demoAttendanceStatus}
              onAttendanceConfirm={() => { setDemoAttendanceStatus('confirmed'); updateActiveSynthetic((business) => appendSyntheticNotification(business,{id:`attendance-confirmed-${activeDemoBusinessId}-${selectedIndustry}`,type:'attendance_pending',title:'נוכחות אושרה',detail:'לקוח אישר נוכחות בדמו',customerName:customerName,recordId:activeAppointments[0]?.id||null,createdAt:new Date().toISOString(),priority:'normal',actionStatus:'resolved'})); }}
              onBook={() => {
                if (selectedIndustry === 'fit') return;
                const selection = industrySelections[selectedIndustry];
                const industryState = { ...state, business: { ...state.business, industry: selectedIndustry }, services: activeIndustryServices, appointments: state.appointments.filter((appointment) => appointment.industry === selectedIndustry) };
                const result = createDemoAppointment(industryState, { industry: selectedIndustry, serviceId: selection.serviceId, dateKey: selection.date, time: selection.time, customerName, customerPhone }, `LM-${state.nextReference}`);
                if (!result.ok) { setMessage(result.code === 'SLOT_CONFLICT' ? 'השעה כבר תפוסה בהדגמה. בחרו שעה אחרת.' : 'לא ניתן לקבוע תור בהגדרות הנוכחיות.'); return false; }
                result.appointment.industry = selectedIndustry;
                result.appointment.demoBusinessId = activeDemoBusinessId;
                setState((current) => applyDemoAppointment(current, result));
                updateActiveSynthetic((business) => appendSyntheticNotification({
                  ...business,
                  syntheticData:{
                    ...business.syntheticData,
                    appointments:[...business.syntheticData.appointments, { ...result.appointment, attendance:'awaiting_confirmation', status:'scheduled' }],
                    actionHistory:[`נוצר תור בדמו ל-${customerName}`, ...business.syntheticData.actionHistory].slice(0,20),
                  },
                },{id:`booking-${result.appointment.id}`,type:'new_booking',title:'תור חדש נקבע',detail:customerName,customerName,recordId:result.appointment.id,createdAt:new Date().toISOString(),priority:'high',actionStatus:'open'}));
                setIndustrySelections((current) => ({ ...current, [selectedIndustry]: { ...current[selectedIndustry], time: '' } }));
                setDemoAttendanceStatus('awaiting_confirmation');
                setMessage(`ההזמנה הדמו נוצרה: ${result.appointment.reference}`);
                return true;
              }}
              fitRegistrations={fitRegistrations}
              onFitWaitlist={(session)=>{setGrowthDemand(current=>[{id:`fit-waitlist-${session.id}-${Date.now()}`,customerName:customerName||'לקוח דמו',phone:customerPhone,serviceName:session.name,preference:'WhatsApp',status:'open'},...current]);updateActiveSynthetic((business)=>appendSyntheticNotification(business,{id:`fit-waitlist-${activeDemoBusinessId}-${session.id}`,type:'waitlist',title:'הרשמה לרשימת המתנה לשיעור',detail:`${customerName||'לקוח דמו'} · ${session.time} · ${session.name}`,customerName:customerName||'לקוח דמו',recordId:session.id,createdAt:new Date().toISOString(),priority:'medium',actionStatus:'open'}));setMessage(`נרשמת לרשימת המתנה לשיעור ${session.time} בדמו.`);}}
              fitSessions={activeDemoBusiness?.fitSessions}
              onFitRegister={(sessionId, customerName, customerPhone) => {
                const sessions = activeDemoBusiness?.fitSessions?.length ? activeDemoBusiness.fitSessions : FIT_SESSIONS;
                const session = sessions.find((item) => item.id === sessionId);
                const result = registerFitSession(fitRegistrationsByBusiness, activeDemoBusinessId, session, customerName, customerPhone);
                if (!result.ok) {
                  setMessage(result.code === 'CAPACITY_FULL' ? 'השיעור מלא. ניתן להצטרף לרשימת המתנה.' : result.code === 'DUPLICATE_REGISTRATION' ? 'כבר רשומה הרשמה לשיעור זה.' : 'יש להזין שם בן לפחות שני תווים וטלפון תקין.');
                  return false;
                }
                setFitRegistrationsByBusiness(result.registrationsByBusiness);
                updateActiveSynthetic((business) => appendSyntheticNotification({
                  ...business,
                  fitSessions:business.fitSessions.map((session) => session.id === sessionId ? { ...session, occupied:Math.min(session.capacity, session.occupied + 1), participants:[...(session.participants || []), customerName] } : session),
                  syntheticData:{ ...business.syntheticData, fitSessions:(business.syntheticData.fitSessions || []).map((session) => session.id === sessionId ? { ...session, occupied:Math.min(session.capacity, session.occupied + 1), participants:[...(session.participants || []), customerName] } : session), actionHistory:[`נרשמה השתתפות בדמו ל-${customerName}`, ...business.syntheticData.actionHistory].slice(0,20) },
                },{id:`fitness-registration-${sessionId}-${customerName}`,type:'fitness',title:'הרשמה חדשה לשיעור',detail:`${customerName} · ${session.name}`,customerName,recordId:sessionId,createdAt:new Date().toISOString(),priority:'medium',actionStatus:'open'}));
                setDemoAttendanceStatus('awaiting_confirmation');
                try { window.sessionStorage.setItem('my-booking-demo-fit-registrations-v1', JSON.stringify(result.registrationsByBusiness)); } catch {}
                setMessage('נרשמת לשיעור הדמו. ניתן לבטל את ההרשמה לדמו.');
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
              onFitCancel={(sessionId) => { const result=cancelFitSession(fitRegistrationsByBusiness,activeDemoBusinessId,sessionId); if(!result.ok){setMessage('הרשמה זו אינה פעילה.'); return;} setFitRegistrationsByBusiness(result.registrationsByBusiness); try{window.sessionStorage.setItem('my-booking-demo-fit-registrations-v1',JSON.stringify(result.registrationsByBusiness));}catch{} updateActiveSynthetic((business) => appendSyntheticNotification({ ...business, fitSessions:business.fitSessions.map((session) => session.id===sessionId ? { ...session, occupied:Math.max(0,session.occupied-1), cancelled:[...(session.cancelled||[]),'לקוח דמו'] } : session), syntheticData:{...business.syntheticData,fitSessions:(business.syntheticData.fitSessions||[]).map((session)=>session.id===sessionId?{...session,occupied:Math.max(0,session.occupied-1),cancelled:[...(session.cancelled||[]),'לקוח דמו']}:session),actionHistory:[`ביטול הרשמה לשיעור בדמו`,...business.syntheticData.actionHistory].slice(0,20)} },{id:`fitness-cancellation-${sessionId}-${Date.now()}`,type:'fitness',title:'ביטול הרשמה לשיעור',detail:'מקום שוחרר בשיעור הקבוצתי',recordId:sessionId,createdAt:new Date().toISOString(),priority:'medium',actionStatus:'open'})); setMessage('הרשמת הדמו בוטלה והמקום חזר להיות זמין.'); setGrowthDemand(current => [{ id:`capacity-${Date.now()}`, customerName:'לקוח פוטנציאלי בדמו', phone:'0500000000', serviceName:'שיעור עם מקום פנוי', preference:'WhatsApp', status:'open' }, ...current]); }}
              onFitReschedule={(sessionId) => { const registered=fitRegistrationsByBusiness[activeDemoBusinessId] || []; const sessions=activeDemoBusiness?.fitSessions || FIT_SESSIONS; const target=sessions.find((session)=>session.id!==sessionId && !registered.includes(session.id) && session.occupied<session.capacity); if(!target){setMessage('אין שיעור חלופי פנוי בדמו.'); return;} const result=rescheduleFitSession(fitRegistrationsByBusiness,activeDemoBusinessId,sessionId,target); if(!result.ok){setMessage(result.code==='CAPACITY_FULL'?'השיעור החלופי מלא.':'לא ניתן לשנות את ההרשמה.'); return;} setFitRegistrationsByBusiness(result.registrationsByBusiness); try{window.sessionStorage.setItem('my-booking-demo-fit-registrations-v1',JSON.stringify(result.registrationsByBusiness));}catch{} setMessage(`ההרשמה שונתה ל-${target.time} בהדגמה.`); }}
            />
          </>
        )}

        {activeView === 'owner' && (
          <OwnerManagement
            business={activeDemoBusiness}
            industry={selectedIndustry}
            metrics={activeSyntheticMetrics}
            formatPrice={formatPrice}
            formatDate={formatDate}
            onUpdateSynthetic={updateActiveSynthetic}
            stateAppointments={state.appointments}
            onOpenCustomer={(customerId)=>{setMessage(`פרופיל לקוח בדמו נבחר: ${customerId}`)}}
            onOpenBooking={() => setActiveView('calendar')}
            onEditServices={() => setActiveView('setup')}
            onCreateAppointment={(input)=>{
              const syntheticAppointments=(activeDemoBusiness?.syntheticData?.appointments||[]).filter((appointment)=>appointment.industry===selectedIndustry&&appointment.status==='scheduled');
              const industryState={...state,business:{...state.business,industry:selectedIndustry},services:activeIndustryServices,appointments:[...state.appointments.filter((appointment)=>appointment.industry===selectedIndustry),...syntheticAppointments]};
              const result=createDemoAppointment(industryState,{...input,industry:selectedIndustry},`LM-${state.nextReference}`);
              if(!result.ok){setMessage('השעה נתקלה או אינה זמינה.');return false;}
              result.appointment.industry=selectedIndustry;
              result.appointment.demoBusinessId=activeDemoBusinessId;
              setState((current)=>applyDemoAppointment(current,result));
              updateActiveSynthetic((businessCopy)=>appendSyntheticNotification({...businessCopy,syntheticData:{...businessCopy.syntheticData,appointments:[...businessCopy.syntheticData.appointments,{...result.appointment,status:'scheduled',attendance:'pending'}],actionHistory:[`נוצר תור ידני בדמו ל-${input.customerName}`,...businessCopy.syntheticData.actionHistory].slice(0,20)}},{id:`manual-booking-${result.appointment.id}`,type:'new_booking',title:'תור ידני נוצר',detail:input.customerName,customerName:input.customerName,recordId:result.appointment.id,createdAt:new Date().toISOString(),priority:'high',actionStatus:'open'}));
              setMessage(`תור ידני נוצר: ${result.appointment.reference}`);
              return true;
            }}
            onCancelAppointment={(appointmentId)=>cancelDemo(appointmentId)}
            onRescheduleAppointment={(appointmentId,alternativeDate,alternativeTime)=>{
              const appointment=state.appointments.find((item)=>item.id===appointmentId);
              if(!appointment)return false;
              const syntheticAppointments=(activeDemoBusiness?.syntheticData?.appointments||[]).filter((item)=>item.industry===selectedIndustry);
              const rescheduleState={...state,services:activeIndustryServices,business:{...state.business,industry:selectedIndustry},appointments:[...state.appointments,...syntheticAppointments]};
              const result=rescheduleDemoAppointment(rescheduleState,appointmentId,alternativeDate,alternativeTime);
              if(!result.ok)return false;
              setState((current)=>applyDemoReschedule(current,result));
              return true;
            }}
            onAttendance={(appointmentId)=>updateActiveSynthetic((businessCopy)=>appendSyntheticNotification({...businessCopy,syntheticData:{...businessCopy.syntheticData,appointments:businessCopy.syntheticData.appointments.map((item)=>item.id===appointmentId?{...item,attendance:'confirmed'}:item)}},{id:`attendance-confirmed-${appointmentId}`,type:'attendance_pending',title:'נוכחות אושרה',detail:'אישור נוכחות עודכן בתור',recordId:appointmentId,createdAt:new Date().toISOString(),priority:'normal',actionStatus:'resolved'}))}
          />
        )}

        {activeView === 'owner-legacy' && (
          <section className="space-y-5">
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">תורים / הרשמות עתידיות</p><p className="mt-2 text-3xl font-black">{activeSyntheticMetrics?.upcomingCount ?? 0}</p></div>
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">ביטולים</p><p className="mt-2 text-3xl font-black">{activeSyntheticMetrics?.cancelledCount ?? 0}</p></div>
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">לקוחות המתנה</p><p className="mt-2 text-3xl font-black">{activeSyntheticMetrics?.waitlistCount ?? 0}</p></div>
              <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4"><p className="text-xs text-[#8a7165]">הכנסה חודשית משוערת</p><p className="mt-2 text-3xl font-black">{formatPrice(activeSyntheticMetrics?.monthlyRevenue ?? 0)}</p></div>
            </div>
            <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4">
              <p className="text-xs font-bold text-[#755f64]">מרכז התראות · הדגמה</p>
              <p className="mt-1 text-sm text-[#4c2031]">{activeDemoBusiness?.syntheticData?.notifications?.[0]?.title || 'עדכון דמו'} · אישור נוכחות: {activeSyntheticMetrics?.confirmedCount ?? 0} מאושרים · {activeSyntheticMetrics?.noShowCount ?? 0} אי-הופעות</p>
              <p className="mt-2 text-xs text-[#806d70]">כל ההודעות והשליחות בדמו בלבד; אין ספק חיצוני פעיל.</p>
              <div className="mt-3 flex flex-wrap gap-2"><span className="rounded-lg border border-[#eadbd2] px-3 py-2 text-xs">{activeSyntheticMetrics?.unreadNotifications ?? 0} התראות שלא נקראו</span><button type="button" onClick={()=>updateActiveSynthetic((business)=>({...business,syntheticData:{...business.syntheticData,notifications:business.syntheticData.notifications.map((item)=>({...item,read:true}))}}))} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#603143]">סימון הכול כנקרא</button></div>
              <div className="mt-3 grid gap-2 sm:grid-cols-2">
                {activeDemoBusiness?.syntheticData?.notifications?.slice(0,4).map((item)=><div key={item.id} className="rounded-lg border border-[#eadbd2] p-3 text-xs"><p className="font-bold text-[#4c2031]">{item.title}</p><p className="mt-1 text-[#755f64]">{item.detail} · {item.read?'נקראה':'לא נקראה'}</p></div>)}
              </div>
            </section>
            <section className="grid gap-3 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5 md:grid-cols-3">
              <div><p className="text-xs font-bold text-[#987a64]">לקוחות פעילים</p><p className="mt-2 text-3xl font-black">{activeSyntheticMetrics?.customerCount ?? 0}</p><p className="mt-2 text-xs text-[#755f64]">לקוחות חוזרים וחדשים מכל היסטוריית הדמו.</p></div>
              <div><p className="text-xs font-bold text-[#987a64]">רשימת המתנה</p><div className="mt-2 space-y-1">{activeDemoBusiness?.syntheticData?.waitlistCustomers?.slice(0,4).map((customer)=><p key={customer.id} className="text-xs text-[#755f64]">{customer.name} · {customer.preferredService}</p>)}</div></div>
              <div><p className="text-xs font-bold text-[#987a64]">לקוחות ללא חזרה</p><div className="mt-2 space-y-1">{activeSyntheticMetrics?.customerFrequency?.filter((customer)=>customer.lastVisitOffset<=-45).slice(0,4).map((customer)=><p key={customer.id} className="text-xs text-[#755f64]">{customer.name} · {customer.visits} ביקורים</p>)}</div></div>
            </section>
            <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div>
                  <p className="text-xs font-bold text-[#987a64]">Smart Fill · הדגמה</p>
                  <h2 className="mt-1 text-xl font-black text-[#4c2031]">מקום שהתפנה</h2>
                  <p className="mt-2 text-sm leading-6 text-[#78666a]">המלצה: {activeDemoBusiness?.syntheticData?.recommendations?.find((item) => item.status==='open')?.detail || 'ללא המלצה פתוחה כרגע'}.</p>
                </div>
                <span className="rounded-full bg-[#edf2e9] px-3 py-1 text-[10px] font-bold text-[#59704c]">מוכן לפעולה</span>
              </div>
              <section className="mt-4">
                <h3 className="text-xs font-bold">מפת תפוסה שבועית</h3>
                <div className="mt-2 grid grid-cols-7 gap-1">
                  {[
                    ['ראשון',0],['שני',1],['שלישי',2],['רביעי',3],['חמישי',4],['שישי',5],['שבת',6],
                  ].map(([day,weekday]) => {
                    const count = activeSyntheticMetrics?.weekdayOccupancy?.find((item) => item.weekday === weekday)?.count ?? 0;
                    const recentCount = Math.round(count / 6);
                    return (
                      <div key={day} className={`rounded-md p-2 text-center text-[10px] ${recentCount>=8?'bg-[#315145] text-white':recentCount>=4?'bg-[#d7e2d4] text-[#315145]':'bg-[#f4eee7] text-[#806d70]'}`}>
                        <p>{day}</p><p className="mt-1 font-bold">{recentCount}</p>
                      </div>
                    );
                  })}
                </div>
              </section>
              <label className="mt-4 block text-xs font-bold">הודעת WhatsApp לעריכה
                <textarea value={whatsappMessage} onChange={event=>setWhatsappMessage(event.target.value)} className="mt-2 min-h-24 w-full rounded-xl border border-[#dfcfc5] p-3 text-sm leading-6" />
              </label>
              <div className="mt-3 flex flex-wrap gap-2">
                <button type="button" onClick={()=>setGrowthOfferAccepted(true)} className="min-h-11 rounded-xl bg-[#5a2439] px-4 py-2 text-sm font-bold text-white">דמו: לקוח אישר הצעה</button>
                <button type="button" onClick={()=>setGrowthDemand(current=>current.map(item=>item.status==='open'?{...item,status:'fulfilled'}:item))} className="min-h-11 rounded-xl border border-[#cdbdad] px-4 py-2 text-sm font-bold text-[#603143]">עדכון הבקשה כטופלה</button>
              </div>
              {growthOfferAccepted && <p role="status" className="mt-3 rounded-lg border border-[#d9e5d8] bg-[#f5f8f2] p-3 text-xs text-[#48634b]">הלקוח אישר בדמו. התור, הקיבולת ומדדי ההמרה התעדכנו בהדגמה בלבד.</p>}
              <section className="mt-4 rounded-lg border border-[#eadbd2] p-3">
                <h3 className="text-xs font-bold">פעולות אחרונות</h3>
                <ul className="mt-2 space-y-1 text-xs text-[#78666a]">
                  <li>{growthOfferAccepted ? 'הצעה דמו אושרה' : 'המלצה נוצרה לנועה ברק'}</li>
                  <li>תצוגת הודעת WhatsApp מוכנה לבדיקה</li>
                </ul>
              </section>
            </section>
            <div className="grid gap-5 lg:grid-cols-[1fr_300px]">
            <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><p className="text-xs font-bold text-[#8a7165]">DEMO OWNER</p><h2 className="mt-1 text-xl font-bold">{personalizedName || activeDemoBusiness?.name || INDUSTRIES.find((item) => item.id === selectedIndustry)?.businessName || 'Studio Luma'}</h2>{selectedIndustry === 'fit' ? <div className="mt-5 space-y-3">{fitRegistrations.length === 0 ? <p className="rounded-xl border border-dashed border-[#d9c8bd] px-4 py-8 text-center text-sm text-[#755f64]">אין הרשמות פעילות בהדגמה.</p> : FIT_SESSIONS.filter((session) => fitRegistrations.includes(session.id)).map((session) => <article key={session.id} className="rounded-xl border border-[#eadbd2] p-4"><p className="font-bold text-[#4c2031]">{session.name}</p><p className="mt-1 text-sm text-[#755f64]">{session.time} · {session.duration} דקות · קיבולת {session.capacity}</p><button type="button" onClick={() => { setFitRegistrationsByBusiness((current) => ({ ...current, [activeDemoBusinessId]:(current[activeDemoBusinessId] || []).filter((id) => id !== session.id) })); setMessage('הרשמת הדמו בוטלה והמקום חזר להיות זמין.'); }} className="mt-3 rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#803f4a]">ביטול הרשמה דמו</button></article>)}</div> : <div className="mt-5 space-y-3">{activeAppointments.length === 0 ? <p className="rounded-xl border border-dashed border-[#d9c8bd] px-4 py-8 text-center text-sm text-[#755f64]">אין תורים פעילים בהדגמה.</p> : activeAppointments.map((appointment) => <article key={appointment.id} className="grid gap-3 rounded-xl border border-[#eadbd2] p-4 sm:grid-cols-[1fr_auto]"><div><p className="font-bold text-[#4c2031]">{appointment.customerName}</p><p className="mt-1 text-sm text-[#755f64]">{formatDate(appointment.date)} · {appointment.time}</p><p className="mt-1 text-xs text-[#987d72]">{appointment.serviceName} · {appointment.duration} דקות · {formatPrice(appointment.price)}</p><p className="mt-2 text-xs font-bold text-[#59704c]">{appointment.reference}</p></div><div className="flex flex-wrap gap-2"><button type="button" onClick={() => rescheduleDemo(appointment.id)} className="self-start rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#684150]">שינוי מועד דמו</button><button type="button" onClick={() => { cancelDemo(appointment.id); setDemoAttendanceStatus('cancelled'); }} className="self-start rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-bold text-[#803f4a]">ביטול דמו</button></div></article>)}</div>}</div>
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
