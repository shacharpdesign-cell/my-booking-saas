'use client';

import { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { getSupabase } from '../../lib/supabase';

const TIME_ZONE = 'Asia/Jerusalem';
const WEEKDAYS = ['ראשון', 'שני', 'שלישי', 'רביעי', 'חמישי', 'שישי', 'שבת'];

function dateKeyInJerusalem(value = new Date()) {
  const fields = new Intl.DateTimeFormat('en-CA', {
    year: 'numeric', month: '2-digit', day: '2-digit', timeZone: TIME_ZONE,
  }).formatToParts(value).reduce((result, part) => {
    result[part.type] = part.value;
    return result;
  }, {});
  return `${fields.year}-${fields.month}-${fields.day}`;
}

function shiftDateKey(dateKey, days) {
  const [year, month, day] = dateKey.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day + days, 12));
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, '0')}-${String(date.getUTCDate()).padStart(2, '0')}`;
}

function weekdayForDate(dateKey) {
  const [year, month, day] = dateKey.split('-').map(Number);
  return new Date(Date.UTC(year, month - 1, day, 12)).getUTCDay();
}

function formatDate(dateKey, options = { weekday: 'long', day: 'numeric', month: 'long' }) {
  return new Intl.DateTimeFormat('he-IL', { ...options, timeZone: 'UTC' })
    .format(new Date(`${dateKey}T12:00:00Z`));
}

function formatTime(instant) {
  return new Intl.DateTimeFormat('he-IL', {
    hour: '2-digit', minute: '2-digit', hour12: false, timeZone: TIME_ZONE,
  }).format(new Date(instant));
}

function formatPrice(value) {
  return new Intl.NumberFormat('he-IL', { style: 'currency', currency: 'ILS', maximumFractionDigits: 0 })
    .format(Number(value) || 0);
}

function sessionModeLabel(mode) {
  return mode === 'group' ? 'קבוצה' : 'אישי';
}

function sessionStatusLabel(status) {
  return ({ scheduled: 'מתוכנן', cancelled: 'בוטל', completed: 'הושלם' })[status] || 'לא ידוע';
}

function registrationStatusLabel(status) {
  return ({ reserved: 'רשום/ה', attended: 'נכח/ה', cancelled: 'בוטל', no_show: 'לא הגיע/ה' })[status] || status;
}

function messageForBookingResult(resultCode) {
  return ({
    SESSION_FULL: 'האימון התמלא. בחרו אימון אחר.',
    ALREADY_REGISTERED: 'המספר הזה כבר רשום לאימון.',
    SESSION_UNAVAILABLE: 'האימון אינו זמין עוד. רעננו את הרשימה.',
    SESSION_CONFLICT: 'לא ניתן להשלים את ההרשמה כעת. נסו שוב.',
    INVALID_INPUT: 'בדקו את השם ומספר הנייד ונסו שוב.',
    PILOT_CLOSED: 'ההרשמה אינה זמינה כרגע.',
  })[resultCode] || 'לא ניתן להשלים את ההרשמה כרגע. נסו שוב.';
}

export default function TrainerModule({ business, services = [], mode = 'public', onLogout }) {
  return mode === 'owner'
    ? <TrainerOwnerPanel business={business} services={services} onLogout={onLogout} />
    : <TrainerPublicBooking business={business} services={services} />;
}

function TrainerOwnerPanel({ business, services, onLogout }) {
  const [view, setView] = useState('dashboard');
  const [rangeStart, setRangeStart] = useState(() => dateKeyInJerusalem());
  const [sessions, setSessions] = useState([]);
  const [sessionsLoading, setSessionsLoading] = useState(false);
  const [refresh, setRefresh] = useState(0);
  const [pageError, setPageError] = useState('');
  const [notice, setNotice] = useState('');
  const [saving, setSaving] = useState(false);
  const sessionMode = 'group';
  const [capacity, setCapacity] = useState('8');
  const [serviceId, setServiceId] = useState('');
  const [sessionDate, setSessionDate] = useState(() => shiftDateKey(dateKeyInJerusalem(), 7));
  const [sessionTime, setSessionTime] = useState('10:00');
  const [selectedSessionId, setSelectedSessionId] = useState('');
  const [registrations, setRegistrations] = useState([]);
  const [registrationsLoading, setRegistrationsLoading] = useState(false);
  const [newCapacity, setNewCapacity] = useState('');
  const [rescheduleDate, setRescheduleDate] = useState('');
  const [rescheduleTime, setRescheduleTime] = useState('');
  const [seriesRows, setSeriesRows] = useState([]);
  const [seriesLoading, setSeriesLoading] = useState(false);
  const [selectedSeriesId, setSelectedSeriesId] = useState('');
  const [weekday, setWeekday] = useState(() => String(weekdayForDate(shiftDateKey(dateKeyInJerusalem(), 7))));
  const [seriesStart, setSeriesStart] = useState(() => shiftDateKey(dateKeyInJerusalem(), 7));
  const [seriesEnd, setSeriesEnd] = useState(() => shiftDateKey(dateKeyInJerusalem(), 35));
  const [seriesExtendThrough, setSeriesExtendThrough] = useState(() => shiftDateKey(dateKeyInJerusalem(), 60));
  const [seriesRescheduleFrom, setSeriesRescheduleFrom] = useState(() => dateKeyInJerusalem());
  const [seriesRescheduleTime, setSeriesRescheduleTime] = useState('10:00');
  const [classRows, setClassRows] = useState(() => services.map(service => ({ ...service })));
  const [classEditingId, setClassEditingId] = useState('');
  const [className, setClassName] = useState('');
  const [classDescription, setClassDescription] = useState('');
  const [classDuration, setClassDuration] = useState('60');
  const [classPrice, setClassPrice] = useState('120');
  const [classCapacity, setClassCapacity] = useState('8');
  const [growthRequests, setGrowthRequests] = useState([]);
  const [growthOpportunities, setGrowthOpportunities] = useState([]);
  const [growthMessage, setGrowthMessage] = useState('');
  const [manualName, setManualName] = useState('');
  const [manualPhone, setManualPhone] = useState('');

  const activeServices = useMemo(() => classRows.filter(service => service.is_active), [classRows]);
  const effectiveServiceId = serviceId || activeServices[0]?.id || '';
  const selectedSession = sessions.find(session => session.session_id === selectedSessionId) || null;
  const selectedSeries = seriesRows.find(series => series.series_id === selectedSeriesId) || seriesRows[0] || null;
  const rangeEnd = rangeStart ? shiftDateKey(rangeStart, 30) : '';

  useEffect(() => {
    if (!rangeStart) return undefined;
    let active = true;
    async function loadSessions() {
      setSessionsLoading(true);
      setPageError('');
      try {
        const { data, error } = await getSupabase().rpc('trainer_owner_list_sessions', {
          p_from: rangeStart,
          p_through: rangeEnd,
        });
        if (error) throw error;
        const rows = data || [];
        if (rows.some(row => !services.some(service => service.id === row.service_id))) {
          throw new Error('תגובת שרת לא צפויה בעת טעינת האימונים.');
        }
        if (active) setSessions(rows.filter(session => session.session_mode === 'group'));
      } catch {
        if (active) setPageError('לא ניתן לטעון את האימונים. בדקו את החיבור ונסו שוב.');
      } finally {
        if (active) setSessionsLoading(false);
      }
    }
    void loadSessions();
    return () => { active = false; };
  }, [rangeStart, rangeEnd, refresh, services]);

  useEffect(() => {
    let active = true;
    async function loadSeries() {
      setSeriesLoading(true);
      try {
        const { data, error } = await getSupabase().rpc('trainer_owner_list_series');
        if (error) throw error;
        const rows = data || [];
        if (rows.some(row => !services.some(service => service.id === row.service_id))) {
          throw new Error('Unexpected service in trainer series response.');
        }
        if (active) setSeriesRows(rows);
      } catch {
        if (active) setPageError('לא ניתן לטעון את הסדרות. בדקו את החיבור ונסו שוב.');
      } finally {
        if (active) setSeriesLoading(false);
      }
    }
    void loadSeries();
    return () => { active = false; };
  }, [business.id, refresh, services]);

  useEffect(() => {
    let active = true;
    void (async () => {
      try {
        const supabase = getSupabase();
        const [requestsResult, opportunitiesResult] = await Promise.all([
          supabase.rpc('growth_owner_list_requests'),
          supabase.rpc('growth_owner_list_opportunities'),
        ]);
        if (!active) return;
        if (!requestsResult.error) setGrowthRequests(requestsResult.data || []);
        if (!opportunitiesResult.error) setGrowthOpportunities(opportunitiesResult.data || []);
      } catch {
        if (active) setGrowthMessage('נתוני Smart Fill אינם זמינים כרגע.');
      }
    })();
    return () => { active = false; };
  }, [business.id, refresh]);

  useEffect(() => {
    if (!selectedSessionId) return undefined;
    let active = true;
    async function loadRegistrations() {
      setRegistrationsLoading(true);
      try {
        const { data, error } = await getSupabase().rpc('trainer_owner_list_registrations', {
          p_session_id: selectedSessionId,
        });
        if (error) throw error;
        if (active) setRegistrations(data || []);
      } catch {
        if (active) setNotice('לא ניתן לטעון את רשימת הנרשמים.');
      } finally {
        if (active) setRegistrationsLoading(false);
      }
    }
    void loadRegistrations();
    return () => { active = false; };
  }, [selectedSessionId, refresh]);


  function resetClassForm() {
    setClassEditingId('');
    setClassName('');
    setClassDescription('');
    setClassDuration('60');
    setClassPrice('120');
    setClassCapacity('8');
  }

  async function saveClassType(event) {
    event.preventDefault();
    const name = className.trim();
    const duration = Number(classDuration);
    const price = Number(classPrice);
    const defaultCapacity = Number(classCapacity);
    if (!name || name.length > 80 || classDescription.length > 500
        || !Number.isInteger(duration) || duration < 1 || duration > 1440
        || !Number.isFinite(price) || price < 0
        || !Number.isInteger(defaultCapacity) || defaultCapacity < 2 || defaultCapacity > 200) {
      setNotice('בדקו את שם סוג האימון, התיאור, משך, מחיר וקיבולת ברירת המחדל.');
      return;
    }
    setSaving(true);
    setNotice('');
    try {
      if (classEditingId) {
        const { data, error } = await getSupabase().rpc('trainer_owner_update_class_type', {
          p_service_id: classEditingId,
          p_name: name,
          p_description: classDescription,
          p_duration_minutes: duration,
          p_price: price,
          p_default_capacity: defaultCapacity,
          p_is_active: true,
        });
        if (error || data !== true) throw error || new Error('Update rejected');
        setClassRows(rows => rows.map(row => row.id === classEditingId
          ? { ...row, name, description: classDescription || null, duration_minutes: duration, price, default_capacity: defaultCapacity, is_active: true }
          : row));
        setNotice('סוג האימון עודכן.');
      } else {
        const { data, error } = await getSupabase().rpc('trainer_owner_create_class_type', {
          p_name: name,
          p_description: classDescription,
          p_duration_minutes: duration,
          p_price: price,
          p_default_capacity: defaultCapacity,
        });
        if (error || !data) throw error || new Error('Creation rejected');
        setClassRows(rows => [...rows, {
          id: data,
          profile_id: business.id,
          name,
          description: classDescription || null,
          duration_minutes: duration,
          price,
          default_capacity: defaultCapacity,
          is_active: true,
        }].sort((a, b) => a.name.localeCompare(b.name, 'he')));
        setNotice('סוג האימון נוסף.');
      }
      resetClassForm();
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן לשמור את סוג האימון. בדקו את הפרטים ונסו שוב.');
    } finally {
      setSaving(false);
    }
  }

  async function toggleClassActive(classType) {
    if (saving) return;
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_update_class_type', {
        p_service_id: classType.id,
        p_name: classType.name,
        p_description: classType.description || '',
        p_duration_minutes: classType.duration_minutes,
        p_price: classType.price,
        p_default_capacity: classType.default_capacity || 8,
        p_is_active: !classType.is_active,
      });
      if (error || data !== true) throw error || new Error('Update rejected');
      setClassRows(rows => rows.map(row => row.id === classType.id ? { ...row, is_active: !row.is_active } : row));
      setNotice(classType.is_active ? 'סוג האימון הושבת.' : 'סוג האימון הופעל.');
    } catch {
      setNotice('לא ניתן לשנות את סטטוס סוג האימון.');
    } finally {
      setSaving(false);
    }
  }

  async function createSession(event) {
    event.preventDefault();
    const parsedCapacity = Number(capacity);
    if (!effectiveServiceId || !sessionDate || !sessionTime
        || (sessionMode === 'individual' ? parsedCapacity !== 1 : !Number.isInteger(parsedCapacity) || parsedCapacity < 2 || parsedCapacity > 200)) {
      setNotice('בדקו את השירות, המועד והקיבולת.');
      return;
    }
    setSaving(true);
    setNotice('');
    try {
      const { error } = await getSupabase().rpc('trainer_owner_create_session', {
        p_service_id: effectiveServiceId,
        p_local_date: sessionDate,
        p_local_start: sessionTime,
        p_session_mode: sessionMode,
        p_capacity: parsedCapacity,
      });
      if (error) throw error;
      setNotice('האימון נוסף ליומן.');
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן ליצור את האימון. בדקו שעות פעילות וזמינות ונסו שוב.');
    } finally {
      setSaving(false);
    }
  }

  async function createSeries(event) {
    event.preventDefault();
    const parsedCapacity = Number(capacity);
    if (!effectiveServiceId || !seriesStart || !seriesEnd || seriesEnd < seriesStart
        || (sessionMode === 'individual' ? parsedCapacity !== 1 : !Number.isInteger(parsedCapacity) || parsedCapacity < 2 || parsedCapacity > 200)) {
      setNotice('בדקו את פרטי הסדרה והקיבולת.');
      return;
    }
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_create_series', {
        p_service_id: effectiveServiceId,
        p_weekday: Number(weekday),
        p_starts_on: seriesStart,
        p_ends_on: seriesEnd,
        p_local_start: sessionTime,
        p_session_mode: sessionMode,
        p_capacity: parsedCapacity,
      });
      if (error || !data) throw error || new Error('Missing series identifier.');
      setSelectedSeriesId(data);
      setNotice('הסדרה נוצרה והמפגשים הקרובים נוספו ליומן.');
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן ליצור את הסדרה. בדקו את השירות, השעות וטווח התאריכים.');
    } finally {
      setSaving(false);
    }
  }

  async function extendSeries() {
    if (!selectedSeries || !seriesExtendThrough || saving) return;
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_extend_series', {
        p_series_id: selectedSeries.series_id,
        p_through_date: seriesExtendThrough,
      });
      if (error) throw error;
      setNotice(`נוספו ${Number(data) || 0} מפגשים לסדרה.`);
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן להאריך את הסדרה. אפשר להוסיף מפגשים עד 90 יום קדימה.');
    } finally {
      setSaving(false);
    }
  }

  async function cancelSeries() {
    if (!selectedSeries || selectedSeries.series_status !== 'active'
        || saving || !window.confirm('לבטל את המפגשים העתידיים בסדרה?')) return;
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_cancel_series', { p_series_id: selectedSeries.series_id });
      if (error || data !== true) throw error || new Error('Series cancellation was rejected.');
      setNotice('הסדרה בוטלה. מפגשים שהסתיימו נשארו בהיסטוריה.');
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן לבטל את הסדרה כרגע.');
    } finally {
      setSaving(false);
    }
  }

  async function changeCapacity() {
    if (!selectedSession) return;
    const nextCapacity = Number(newCapacity);
    if (!Number.isInteger(nextCapacity)) {
      setNotice('יש להזין קיבולת שלמה.');
      return;
    }
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_set_capacity', {
        p_session_id: selectedSession.session_id,
        p_capacity: nextCapacity,
      });
      if (error) throw error;
      if (data !== true) {
        setNotice('הקיבולת לא יכולה להיות נמוכה ממספר המקומות השמורים או מהתפוסה של סוג האימון.');
        return;
      }
      setNotice('הקיבולת עודכנה.');
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן לעדכן את הקיבולת כרגע.');
    } finally {
      setSaving(false);
    }
  }

  async function mutateSession(rpcName, args, successMessage) {
    if (!selectedSession || saving) return;
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc(rpcName, args);
      if (error) throw error;
      if (data !== true) throw new Error('Mutation was rejected.');
      setNotice(successMessage);
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן לעדכן את האימון. בדקו שהמועד והשינויים תקינים.');
    } finally {
      setSaving(false);
    }
  }

  async function rescheduleSession(event) {
    event.preventDefault();
    if (!selectedSession || !rescheduleDate || !rescheduleTime) return;
    await mutateSession('trainer_owner_reschedule_session', {
      p_session_id: selectedSession.session_id,
      p_local_date: rescheduleDate,
      p_local_start: rescheduleTime,
    }, 'מועד האימון עודכן.');
  }

  async function addManualRegistration(event) {
    event.preventDefault();
    if (!selectedSession || saving) return;
    const name = manualName.trim();
    const phone = manualPhone.trim();
    const normalizedPhone = phone.replace(/[^0-9+]/g, '').replace(/^05(?=[0-9]{8}$)/, '+9725');
    if (!name || !/^\+9725[0-9]{8}$/.test(normalizedPhone)) {
      setNotice('בדקו את שם המשתתף ומספר הנייד הישראלי.');
      return;
    }
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_add_registration', {
        p_session_id: selectedSession.session_id,
        p_customer_name: name,
        p_customer_phone: normalizedPhone,
      });
      if (error || !data) throw error || new Error('Registration rejected');
      setManualName('');
      setManualPhone('');
      setNotice('המשתתף נרשם לאימון.');
      setRefresh(value => value + 1);
    } catch (error) {
      setNotice(error?.message?.includes('full') ? 'האימון מלא; אין מקום נוסף.' : 'לא ניתן להוסיף את המשתתף. בדקו כפילות, קיבולת ומועד האימון.');
    } finally {
      setSaving(false);
    }
  }

  async function rescheduleFollowing() {
    if (!selectedSeries || saving || selectedSeries.series_status !== 'active') return;
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_reschedule_following', {
        p_series_id: selectedSeries.series_id,
        p_from_date: seriesRescheduleFrom,
        p_local_start: seriesRescheduleTime,
      });
      if (error) throw error;
      setNotice(`עודכנו ${Number(data) || 0} מפגשים עתידיים בסדרה.`);
      setRefresh(value => value + 1);
    } catch {
      setNotice('לא ניתן לשנות את המפגשים העתידיים. בדקו את המועד וההתנגשויות.');
    } finally {
      setSaving(false);
    }
  }

  async function setRegistrationStatus(registrationId, status) {
    if (saving) return;
    setSaving(true);
    setNotice('');
    try {
      const { data, error } = await getSupabase().rpc('trainer_owner_set_registration_status', {
        p_registration_id: registrationId,
        p_status: status,
      });
      if (error) throw error;
      if (data !== true) throw new Error('Registration status update was rejected.');
      setNotice('סטטוס ההרשמה עודכן.');
      setRefresh(value => value + 1);
    } catch {
      setNotice(status === 'attended' || status === 'no_show'
        ? 'אפשר לעדכן נוכחות רק לאחר סיום האימון.'
        : 'לא ניתן לעדכן את סטטוס ההרשמה.');
    } finally {
      setSaving(false);
    }
  }

  const fieldClass = 'mt-1 w-full rounded-lg border border-[#d8c8bd] bg-white px-3 py-2 text-sm text-[#37272e] outline-none focus:border-[#7b3b51] focus:ring-2 focus:ring-[#ead8dd]';
  const sessionsByDate = useMemo(() => {
    const grouped = new Map();
    for (const session of sessions) {
      const rows = grouped.get(session.session_date) || [];
      rows.push(session);
      grouped.set(session.session_date, rows);
    }
    return Array.from(grouped.entries()).sort((a, b) => a[0].localeCompare(b[0]));
  }, [sessions]);

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="min-h-svh bg-[#f5f3ed] px-4 py-6 text-[#283632] sm:px-7 sm:py-9">
      <div className="mx-auto max-w-6xl">
        <header className="mb-6 flex flex-wrap items-center justify-between gap-4 border-b border-[#d9dfd4] pb-5">
          <div>
            <p className="text-xs font-semibold text-[#587067]">ניהול אימונים</p>
            <h1 className="mt-1 text-2xl font-semibold text-[#243932]">{business.business_name}</h1>
            <p className="mt-1 text-sm text-[#64756e]">יומן אימונים, סדרות והרשמות</p>
          </div>
          <div className="flex items-center gap-2">
            <Link href={`/${encodeURIComponent(business.slug)}`} target="_blank" rel="noreferrer" className="rounded-lg border border-[#b8c6ba] bg-white px-3 py-2 text-sm font-medium text-[#315145] hover:bg-[#f5f8f3]">העמוד הציבורי</Link>
            <button type="button" onClick={onLogout} className="rounded-lg px-3 py-2 text-sm text-[#6b5b59] hover:bg-white">התנתקות</button>
          </div>
        </header>

        <div role="tablist" aria-label="ניהול אימונים" className="mb-5 flex gap-2 border-b border-[#d9dfd4]">
          {[['dashboard', 'בית'], ['sessions', 'יומן'], ['series', 'סדרות'], ['types', 'סוגי אימונים']].map(([id, label]) => (
            <button key={id} type="button" role="tab" aria-selected={view === id} onClick={() => { setView(id); setNotice(''); }} className={`min-h-11 border-b-2 px-4 text-sm ${view === id ? 'border-[#315145] font-semibold text-[#315145]' : 'border-transparent text-[#687770]'}`}>
              {label}
            </button>
          ))}
          {rangeStart && <p className="mr-auto self-center text-xs text-[#738078]">{formatDate(rangeStart)} – {formatDate(rangeEnd, { day: 'numeric', month: 'long' })}</p>}
        </div>

        {pageError && <p role="alert" className="mb-4 rounded-lg border border-[#dfc0b9] bg-[#fff4f0] p-3 text-sm text-[#7b3540]">{pageError}</p>}
        {notice && <p role="status" className="mb-4 rounded-lg border border-[#cbd8cc] bg-[#f4f8f2] p-3 text-sm text-[#385a49]">{notice}</p>}
        <div className="mb-5 grid grid-cols-3 gap-2">
          <div className="rounded-lg border border-[#d9e0d7] bg-white p-3"><p className="text-xs text-[#718078]">מפגשים בטווח</p><p className="mt-1 text-lg font-semibold">{sessions.length}</p></div>
          <div className="rounded-lg border border-[#d9e0d7] bg-white p-3"><p className="text-xs text-[#718078]">מקומות שמורים</p><p className="mt-1 text-lg font-semibold">{sessions.reduce((total, session) => total + Number(session.occupied_seats || 0), 0)}</p></div>
          <div className="rounded-lg border border-[#d9e0d7] bg-white p-3"><p className="text-xs text-[#718078]">מקומות פנויים</p><p className="mt-1 text-lg font-semibold">{sessions.reduce((total, session) => total + Math.max(0, Number(session.capacity || 0) - Number(session.occupied_seats || 0)), 0)}</p></div>
        </div>

        {view === 'dashboard' ? (
          <div className="space-y-5">
            <section className="grid grid-cols-2 gap-3 sm:grid-cols-5">
              <button type="button" onClick={()=>setView('sessions')} className="rounded-lg border border-[#d9e0d7] bg-white p-4 text-right"><p className="text-xs text-[#718078]">מפגשים מתוכננים</p><p className="mt-2 text-2xl font-semibold">{sessions.filter(session=>session.session_status==='scheduled').length}</p></button>
              <button type="button" onClick={()=>setView('sessions')} className="rounded-lg border border-[#d9e0d7] bg-white p-4 text-right"><p className="text-xs text-[#718078]">הרשמות פעילות</p><p className="mt-2 text-2xl font-semibold">{sessions.reduce((total,session)=>total+Number(session.occupied_seats||0),0)}</p></button>
              <button type="button" onClick={()=>setView('sessions')} className="rounded-lg border border-[#d9e0d7] bg-white p-4 text-right"><p className="text-xs text-[#718078]">מקומות פנויים</p><p className="mt-2 text-2xl font-semibold">{sessions.reduce((total,session)=>total+Math.max(0,Number(session.capacity||0)-Number(session.occupied_seats||0)),0)}</p></button>
              <button type="button" onClick={()=>setView('sessions')} className="rounded-lg border border-[#d9e0d7] bg-white p-4 text-right"><p className="text-xs text-[#718078]">מפגשים מלאים</p><p className="mt-2 text-2xl font-semibold">{sessions.filter(session=>Number(session.occupied_seats||0)>=Number(session.capacity||0)).length}</p></button>
              <button type="button" onClick={()=>setView('sessions')} className="rounded-lg border border-[#d9e0d7] bg-white p-4 text-right"><p className="text-xs text-[#718078]">תפוסה נמוכה</p><p className="mt-2 text-2xl font-semibold">{sessions.filter(session=>session.session_status==='scheduled' && Number(session.capacity||0)>0 && Number(session.occupied_seats||0)/Number(session.capacity||1)<0.5).length}</p></button>
            </section>
            <section className="grid gap-4 lg:grid-cols-2">
              <article className="rounded-lg border border-[#d9e0d7] bg-white p-4">
                <h2 className="text-base font-semibold">Smart Growth · פעולות קיבולת</h2>
                <p className="mt-2 text-sm text-[#718078]">בקשות פתוחות: {growthRequests.filter(request=>request.status==='open').length}</p>
                <p className="mt-1 text-sm text-[#718078]">המלצות פתוחות: {growthOpportunities.length}</p>
                <p className="mt-1 text-sm text-[#718078]">מקומות פנויים: {sessions.reduce((total, session) => total + Math.max(0, Number(session.capacity||0)-Number(session.occupied_seats||0)), 0)}</p>
                {growthMessage && <p role="status" className="mt-3 text-xs text-[#385a49]">{growthMessage}</p>}
                <button type="button" onClick={()=>setView('sessions')} className="mt-4 rounded-lg border border-[#9aafa0] px-3 py-2 text-sm text-[#315145]">בדיקת מפגשים פנויים</button>
              </article>
              <article className="rounded-lg border border-[#d9e0d7] bg-white p-4">
                <h2 className="text-base font-semibold">אימונים הדורשים תשומת לב</h2>
                <ul className="mt-3 space-y-2">
                  {sessions.filter(session=>session.session_status==='scheduled' && (Number(session.occupied_seats||0)>=Number(session.capacity||0) || Number(session.occupied_seats||0)/Number(session.capacity||1)<0.5)).slice(0,6).map(session=>(
                    <li key={session.session_id}><button type="button" onClick={()=>{setView('sessions');setSelectedSessionId(session.session_id);setNewCapacity(String(session.capacity));}} className="w-full rounded-md border border-[#e3e8e0] px-3 py-2 text-right text-sm hover:bg-[#f7f9f5]"><span className="font-medium">{session.service_name}</span><span className="mt-1 block text-xs text-[#718078]">{formatDate(session.session_date)} · {formatTime(session.start_time)} · {session.occupied_seats}/{session.capacity}</span></button></li>
                  ))}
                  {sessions.filter(session=>session.session_status==='scheduled' && (Number(session.occupied_seats||0)>=Number(session.capacity||0) || Number(session.occupied_seats||0)/Number(session.capacity||1)<0.5)).length===0 && <li className="text-sm text-[#718078]">אין מפגשים חריגים בטווח הנבחר.</li>}
                </ul>
              </article>
            </section>
          </div>
        ) : view === 'sessions' ? (
          <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1.15fr)_minmax(19rem,.85fr)]">
            <section className="min-w-0">
              <div className="mb-3 flex items-center justify-between gap-3">
                <h2 className="text-lg font-semibold">לוח אימונים</h2>
                <div className="flex gap-2">
                  <button type="button" onClick={() => setRangeStart(current => current ? shiftDateKey(current, -30) : '')} disabled={!rangeStart || rangeStart <= dateKeyInJerusalem()} className="rounded-md border border-[#c8d1c8] bg-white px-3 py-2 text-sm disabled:opacity-40">הקודם</button>
                  <button type="button" onClick={() => setRangeStart(current => current ? shiftDateKey(current, 30) : '')} disabled={!rangeStart} className="rounded-md border border-[#c8d1c8] bg-white px-3 py-2 text-sm disabled:opacity-40">הבא</button>
                </div>
              </div>
              {sessionsLoading ? <p role="status" className="py-8 text-sm text-[#687770]">טוען אימונים...</p> : sessions.length === 0 ? (
                <p className="rounded-lg border border-dashed border-[#bdc9bf] bg-white/70 p-6 text-center text-sm text-[#687770]">אין אימונים בטווח התאריכים הזה.</p>
              ) : (
                <div className="space-y-4">
                  {sessionsByDate.map(([date, rows]) => (
                    <section key={date}>
                      <h3 className="mb-2 text-sm font-semibold text-[#4d6258]">{formatDate(date)}</h3>
                      <div className="divide-y divide-[#e3e8e0] overflow-hidden rounded-lg border border-[#dbe1d8] bg-white">
                        {rows.map(session => (
                          <button key={session.session_id} type="button" aria-pressed={selectedSessionId === session.session_id} onClick={() => { setSelectedSessionId(session.session_id); setRegistrations([]); setNewCapacity(String(session.capacity)); setRescheduleDate(session.session_date); setRescheduleTime(formatTime(session.start_time)); }} className={`grid w-full grid-cols-[4.5rem_minmax(0,1fr)_auto] items-center gap-3 px-3 py-3 text-right hover:bg-[#f7f9f5] ${selectedSessionId === session.session_id ? 'bg-[#eef4ed]' : ''}`}>
                            <span className="text-sm font-semibold tabular-nums text-[#315145]">{formatTime(session.start_time)}</span>
                            <span className="min-w-0">
                              <span className="block truncate text-sm font-medium">{session.service_name}</span>
                              <span className="mt-1 block text-xs text-[#718078]">{sessionModeLabel(session.session_mode)} · {session.occupied_seats}/{session.capacity} מקומות · {formatPrice(services.find(service => service.id === session.service_id)?.price)}</span>
                            </span>
                            <span className={`rounded-full px-2 py-1 text-[11px] ${session.session_status === 'scheduled' ? 'bg-[#edf4eb] text-[#426147]' : 'bg-[#eef0ec] text-[#66716a]'}`}>{sessionStatusLabel(session.session_status)}</span>
                          </button>
                        ))}
                      </div>
                    </section>
                  ))}
                </div>
              )}

              {selectedSession && (
                <section className="mt-5 rounded-lg border border-[#cbd6cc] bg-white p-4">
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div>
                      <h2 className="font-semibold">{selectedSession.service_name} · {formatDate(selectedSession.session_date)} · {formatTime(selectedSession.start_time)}</h2>
                      <p className="mt-1 text-xs text-[#708078]">{selectedSession.occupied_seats} מתוך {selectedSession.capacity} מקומות תפוסים · {sessionStatusLabel(selectedSession.session_status)}</p>
                    </div>
                    <button type="button" onClick={() => { setSelectedSessionId(''); setRegistrations([]); }} className="rounded-md px-2 py-1 text-sm text-[#607168] hover:bg-[#f0f3ed]">סגירה</button>
                  </div>
                  {selectedSession.session_status === 'scheduled' && (
                    <div className="mt-4 grid gap-4 border-t border-[#e4e9e2] pt-3 md:grid-cols-2">
                      <div className="space-y-2">
                        <h3 className="text-sm font-semibold">קיבולת ומועד</h3>
                        <div className="flex gap-2">
                          <label className="min-w-0 flex-1 text-xs">קיבולת
                            <input type="number" min={selectedSession.session_mode === 'individual' ? 1 : 2} max={200} value={newCapacity} onChange={event => setNewCapacity(event.target.value)} className={fieldClass} />
                          </label>
                          <button type="button" disabled={saving} onClick={changeCapacity} className="self-end rounded-lg bg-[#315145] px-3 py-2 text-sm font-medium text-white disabled:opacity-50">שמירה</button>
                        </div>
                        <form onSubmit={rescheduleSession} className="grid grid-cols-2 gap-2">
                          <label className="text-xs">תאריך<input type="date" required value={rescheduleDate} onChange={event => setRescheduleDate(event.target.value)} className={fieldClass} /></label>
                          <label className="text-xs">שעה<input type="time" required value={rescheduleTime} onChange={event => setRescheduleTime(event.target.value)} className={fieldClass} /></label>
                          <button type="submit" disabled={saving} className="col-span-2 rounded-lg border border-[#9aafa0] px-3 py-2 text-sm font-medium text-[#315145] disabled:opacity-50">שינוי מועד</button>
                        </form>
                        <div className="flex flex-wrap gap-2">
                          <button type="button" disabled={saving} onClick={() => mutateSession('trainer_owner_cancel_session', { p_session_id: selectedSession.session_id }, 'האימון בוטל; ההרשמות השמורות בוטלו.')} className="rounded-lg border border-[#d5b9b5] px-3 py-2 text-xs text-[#7b3c44] disabled:opacity-50">ביטול אימון</button>
                          {new Date(selectedSession.end_time) <= new Date() && <button type="button" disabled={saving} onClick={() => mutateSession('trainer_owner_complete_session', { p_session_id: selectedSession.session_id }, 'האימון סומן כהושלם.')} className="rounded-lg border border-[#bdcdbb] px-3 py-2 text-xs text-[#3e664a] disabled:opacity-50">סיום אימון</button>}
                        </div>
                      </div>
                    </div>
                  )}
                  <div className="mt-4 border-t border-[#e4e9e2] pt-3">
                    <h3 className="text-sm font-semibold">נרשמים</h3>
                    {registrationsLoading ? <p role="status" className="py-3 text-xs text-[#718078]">טוען הרשמות...</p> : registrations.length === 0 ? <p className="py-3 text-xs text-[#718078]">אין הרשמות לאימון.</p> : (
                      <ul className="mt-2 divide-y divide-[#e4e9e2]">
                        {registrations.map(registration => (
                          <li key={registration.registration_id} className="py-3">
                            <div className="flex items-start justify-between gap-3">
                              <div className="min-w-0">
                                <p className="truncate text-sm font-medium">{registration.customer_name}</p>
                                <p dir="ltr" className="mt-1 text-left text-xs text-[#718078]">{registration.customer_phone}</p>
                              </div>
                              <span className="shrink-0 text-xs text-[#5b6d63]">{registrationStatusLabel(registration.registration_status)}</span>
                            </div>
                            <div className="mt-2 flex flex-wrap gap-2">
                              {registration.registration_status === 'reserved' && (new Date(selectedSession.end_time) <= new Date()) && <>
                                <button type="button" disabled={saving} onClick={() => setRegistrationStatus(registration.registration_id, 'attended')} className="rounded-md bg-[#edf4eb] px-2.5 py-1.5 text-xs text-[#3d6545] disabled:opacity-50">נכח/ה</button>
                                <button type="button" disabled={saving} onClick={() => setRegistrationStatus(registration.registration_id, 'no_show')} className="rounded-md bg-[#f2efeb] px-2.5 py-1.5 text-xs text-[#6b5b56] disabled:opacity-50">לא הגיע/ה</button>
                              </>}
                              {registration.registration_status === 'reserved' && selectedSession.session_status === 'scheduled' && <button type="button" disabled={saving} onClick={() => setRegistrationStatus(registration.registration_id, 'cancelled')} className="rounded-md px-2.5 py-1.5 text-xs text-[#8a4447] hover:bg-[#fbf0ed] disabled:opacity-50">ביטול הרשמה</button>}
                            </div>
                          </li>
                        ))}
                      </ul>
                    )}
                    {selectedSession.session_status === 'scheduled' && <form onSubmit={addManualRegistration} className="mt-3 grid gap-2 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto]">
                      <input required maxLength={80} value={manualName} onChange={event => setManualName(event.target.value)} placeholder="שם משתתף" className={fieldClass} />
                      <input required dir="ltr" value={manualPhone} onChange={event => setManualPhone(event.target.value)} placeholder="050-0000000" className={fieldClass} />
                      <button type="submit" disabled={saving} className="self-end rounded-lg bg-[#315145] px-3 py-2 text-xs font-semibold text-white disabled:opacity-50">הוספת משתתף</button>
                    </form>}
                  </div>
                </section>
              )}
            </section>

            <section className="rounded-lg border border-[#d9e0d7] bg-white p-4 sm:p-5">
              <h2 className="text-base font-semibold">הוספת אימון חד-פעמי</h2>
              <form onSubmit={createSession} className="mt-4 space-y-3">
                <label className="block text-xs font-medium">שירות
                  <select required value={effectiveServiceId} onChange={event => {
                    setServiceId(event.target.value);
                    const selectedService = activeServices.find(service => service.id === event.target.value);
                    if (selectedService?.default_capacity) setCapacity(String(selectedService.default_capacity));
                  }} className={fieldClass}>
                    <option value="">בחירת שירות</option>
                    {activeServices.map(service => <option key={service.id} value={service.id}>{service.name} · {service.duration_minutes} דקות</option>)}
                  </select>
                </label>
                <div className="grid grid-cols-2 gap-2">
                  <label className="text-xs font-medium">תאריך<input type="date" required value={sessionDate} onChange={event => setSessionDate(event.target.value)} className={fieldClass} /></label>
                  <label className="text-xs font-medium">שעה<input type="time" required value={sessionTime} onChange={event => setSessionTime(event.target.value)} className={fieldClass} /></label>
                </div>
                <ModeCapacity capacity={capacity} setCapacity={setCapacity} fieldClass={fieldClass} />
                <button type="submit" disabled={saving || activeServices.length === 0} className="w-full rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{saving ? 'שומר...' : 'הוספת אימון'}</button>
              </form>
              {activeServices.length === 0 && <p className="mt-3 text-xs text-[#806d70]">אין שירותים פעילים שאפשר לשבץ.</p>}
            </section>
          </div>
        ) : view === 'series' ? (
          <div className="grid items-start gap-5 lg:grid-cols-2">
            <section className="rounded-lg border border-[#d9e0d7] bg-white p-4 sm:p-5">
              <h2 className="text-base font-semibold">יצירת סדרה שבועית</h2>
              <form onSubmit={createSeries} className="mt-4 space-y-3">
                <label className="block text-xs font-medium">שירות
                  <select required value={effectiveServiceId} onChange={event => {
                    setServiceId(event.target.value);
                    const selectedService = activeServices.find(service => service.id === event.target.value);
                    if (selectedService?.default_capacity) setCapacity(String(selectedService.default_capacity));
                  }} className={fieldClass}>
                    <option value="">בחירת שירות</option>
                    {activeServices.map(service => <option key={service.id} value={service.id}>{service.name}</option>)}
                  </select>
                </label>
                <div className="grid grid-cols-2 gap-2">
                  <label className="text-xs font-medium">יום בשבוע<select value={weekday} onChange={event => setWeekday(event.target.value)} className={fieldClass}>{WEEKDAYS.map((day, index) => <option key={day} value={index}>{day}</option>)}</select></label>
                  <label className="text-xs font-medium">שעה<input type="time" required value={sessionTime} onChange={event => setSessionTime(event.target.value)} className={fieldClass} /></label>
                  <label className="text-xs font-medium">מתאריך<input type="date" required value={seriesStart} onChange={event => setSeriesStart(event.target.value)} className={fieldClass} /></label>
                  <label className="text-xs font-medium">עד תאריך<input type="date" required value={seriesEnd} min={seriesStart} onChange={event => setSeriesEnd(event.target.value)} className={fieldClass} /></label>
                </div>
                <ModeCapacity capacity={capacity} setCapacity={setCapacity} fieldClass={fieldClass} />
                <button type="submit" disabled={saving || activeServices.length === 0} className="w-full rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{saving ? 'יוצר...' : 'יצירת סדרה'}</button>
              </form>
              {activeServices.length === 0 && <p className="mt-3 text-xs text-[#806d70]">אין שירותים פעילים לסדרה.</p>}
            </section>

            <section className="rounded-lg border border-[#d9e0d7] bg-white p-4 sm:p-5">
              <h2 className="text-base font-semibold">סדרות קיימות</h2>
              {seriesLoading ? <p role="status" className="mt-3 text-xs text-[#718078]">טוען סדרות...</p> : seriesRows.length === 0 ? (
                <p className="mt-3 text-sm text-[#718078]">עדיין לא נוצרו סדרות אימונים.</p>
              ) : <ul className="mt-3 max-h-72 divide-y divide-[#e3e8e0] overflow-y-auto">
                {seriesRows.map(series => (
                  <li key={series.series_id}>
                    <button type="button" aria-pressed={selectedSeries?.series_id === series.series_id} onClick={() => setSelectedSeriesId(series.series_id)} className={`w-full rounded-md px-2 py-3 text-right hover:bg-[#f5f8f3] ${selectedSeries?.series_id === series.series_id ? 'bg-[#eef4ed]' : ''}`}>
                      <span className="flex items-center justify-between gap-2">
                        <span className="truncate text-sm font-medium">{series.service_name} · {WEEKDAYS[series.weekday]} · {series.local_start.slice(0, 5)}</span>
                        <span className={`shrink-0 rounded-full px-2 py-1 text-[10px] ${series.series_status === 'active' ? 'bg-[#edf4eb] text-[#426147]' : 'bg-[#eef0ec] text-[#66716a]'}`}>{series.series_status === 'active' ? 'פעילה' : 'בוטלה'}</span>
                      </span>
                      <span className="mt-1 block text-xs text-[#718078]">{formatDate(series.starts_on)} – {formatDate(series.ends_on)} · {series.materialized_sessions} מפגשים</span>
                    </button>
                  </li>
                ))}
              </ul>}
              {selectedSeries && (
                <div className="mt-4 border-t border-[#e4e9e2] pt-4">
                  <p className="text-sm font-medium">{selectedSeries.service_name} · {WEEKDAYS[selectedSeries.weekday]} · {selectedSeries.local_start.slice(0, 5)}</p>
                  <p className="mt-1 text-xs text-[#718078]">{sessionModeLabel(selectedSeries.session_mode)} · קיבולת {selectedSeries.capacity} · {selectedSeries.materialized_sessions} מפגשים</p>
                  <label className="mt-4 block text-xs font-medium">הארכה עד<input type="date" value={seriesExtendThrough} min={selectedSeries.starts_on} onChange={event => setSeriesExtendThrough(event.target.value)} className={fieldClass} /></label>
                  <div className="mt-3 grid grid-cols-2 gap-2">
                    <label className="text-xs font-medium">שינוי ממועד<input type="date" value={seriesRescheduleFrom} min={dateKeyInJerusalem()} onChange={event => setSeriesRescheduleFrom(event.target.value)} className={fieldClass} /></label>
                    <label className="text-xs font-medium">שעה חדשה<input type="time" value={seriesRescheduleTime} onChange={event => setSeriesRescheduleTime(event.target.value)} className={fieldClass} /></label>
                  </div>
                  <div className="mt-3 flex flex-wrap gap-2">
                    <button type="button" disabled={saving || selectedSeries.series_status !== 'active' || !seriesRescheduleFrom} onClick={rescheduleFollowing} className="rounded-lg border border-[#9aafa0] px-3 py-2 text-sm font-medium text-[#315145] disabled:opacity-50">שינוי מפגשים עתידיים</button>
                    <button type="button" disabled={saving || selectedSeries.series_status !== 'active' || !seriesExtendThrough} onClick={extendSeries} className="rounded-lg border border-[#9aafa0] px-3 py-2 text-sm font-medium text-[#315145] disabled:opacity-50">הארכה</button>
                    <button type="button" disabled={saving || selectedSeries.series_status !== 'active'} onClick={cancelSeries} className="rounded-lg border border-[#d5b9b5] px-3 py-2 text-sm text-[#7b3c44] disabled:opacity-50">ביטול מפגשים עתידיים</button>
                  </div>
                </div>
              )}
            </section>
          </div>
        ) : (
          <div className="grid items-start gap-5 lg:grid-cols-[minmax(18rem,.8fr)_minmax(0,1.2fr)]">
            <section className="rounded-lg border border-[#d9e0d7] bg-white p-4 sm:p-5">
              <h2 className="text-base font-semibold">{classEditingId ? 'עריכת סוג אימון' : 'הוספת סוג אימון'}</h2>
              <form onSubmit={saveClassType} className="mt-4 space-y-3">
                <label className="block text-xs font-medium">שם האימון
                  <input required maxLength={80} value={className} onChange={event => setClassName(event.target.value)} placeholder="לדוגמה: פילאטיס" className={fieldClass} />
                </label>
                <label className="block text-xs font-medium">תיאור
                  <textarea maxLength={500} value={classDescription} onChange={event => setClassDescription(event.target.value)} placeholder="רמת קושי, ציוד ומיקוד האימון" className={`${fieldClass} min-h-20`} />
                </label>
                <div className="grid grid-cols-3 gap-2">
                  <label className="text-xs font-medium">משך בדקות<input required type="number" min="1" max="1440" value={classDuration} onChange={event => setClassDuration(event.target.value)} className={fieldClass} /></label>
                  <label className="text-xs font-medium">מחיר ₪<input required type="number" min="0" step="0.01" value={classPrice} onChange={event => setClassPrice(event.target.value)} className={fieldClass} /></label>
                  <label className="text-xs font-medium">קיבולת<input required type="number" min="2" max="200" value={classCapacity} onChange={event => setClassCapacity(event.target.value)} className={fieldClass} /></label>
                </div>
                <div className="flex gap-2">
                  <button type="submit" disabled={saving} className="rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{saving ? 'שומר...' : classEditingId ? 'שמירת סוג אימון' : 'הוספת סוג אימון'}</button>
                  {classEditingId && <button type="button" onClick={resetClassForm} className="rounded-lg border border-[#c8d1c8] px-3 py-2 text-sm">ביטול עריכה</button>}
                </div>
              </form>
            </section>
            <section className="rounded-lg border border-[#d9e0d7] bg-white p-4 sm:p-5">
              <h2 className="text-base font-semibold">סוגי אימונים</h2>
              {classRows.length === 0 ? <p className="mt-3 text-sm text-[#718078]">עדיין לא הוגדרו סוגי אימונים.</p> : (
                <ul className="mt-3 divide-y divide-[#e3e8e0]">
                  {classRows.map(classType => (
                    <li key={classType.id} className="py-3">
                      <div className="flex items-start justify-between gap-3">
                        <div className="min-w-0">
                          <p className="truncate text-sm font-semibold">{classType.name}</p>
                          {classType.description && <p className="mt-1 text-xs text-[#718078]">{classType.description}</p>}
                          <p className="mt-1 text-xs text-[#718078]">{classType.duration_minutes} דקות · {formatPrice(classType.price)} · קיבולת {classType.default_capacity || 8}</p>
                        </div>
                        <div className="flex shrink-0 gap-2">
                          <button type="button" onClick={() => { setClassEditingId(classType.id); setClassName(classType.name); setClassDescription(classType.description || ''); setClassDuration(String(classType.duration_minutes)); setClassPrice(String(classType.price)); setClassCapacity(String(classType.default_capacity || 8)); }} className="rounded-md border border-[#c8d1c8] px-2 py-1 text-xs">עריכה</button>
                          <button type="button" disabled={saving} onClick={() => toggleClassActive(classType)} className="rounded-md border border-[#d5b9b5] px-2 py-1 text-xs text-[#7b3c44] disabled:opacity-50">{classType.is_active ? 'השבתה' : 'הפעלה'}</button>
                        </div>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          </div>
        )}
      </div>
    </main>
  );
}

function ModeCapacity({ capacity, setCapacity, fieldClass }) {
  return (
    <div className="grid grid-cols-2 gap-2">
      <label className="text-xs font-medium">סוג אימון
        <input value="קבוצה" readOnly className={fieldClass} />
      </label>
      <label className="text-xs font-medium">מקומות
        <input type="number" min={2} max={200} required value={capacity} onChange={event => setCapacity(event.target.value)} className={fieldClass} />
      </label>
    </div>
  );
}

function TrainerPublicBooking({ business, services }) {
  const [rangeStart, setRangeStart] = useState(() => dateKeyInJerusalem());
  const [sessions, setSessions] = useState([]);
  const [selectedSessionId, setSelectedSessionId] = useState('');
  const [sessionsLoading, setSessionsLoading] = useState(false);
  const [pageError, setPageError] = useState('');
  const [bookingError, setBookingError] = useState('');
  const [customerName, setCustomerName] = useState('');
  const [phone, setPhone] = useState('');
  const [saving, setSaving] = useState(false);
  const [notice, setNotice] = useState('');
  const [managementUrl, setManagementUrl] = useState('');
  const [copied, setCopied] = useState(false);
  const [refresh, setRefresh] = useState(0);
  const [demandName, setDemandName] = useState('');
  const [demandPhone, setDemandPhone] = useState('');
  const [demandConsent, setDemandConsent] = useState(false);
  const [demandOfferConsent, setDemandOfferConsent] = useState(false);

  const throughDate = rangeStart ? shiftDateKey(rangeStart, 30) : '';
  const selectedSession = sessions.find(session => session.session_id === selectedSessionId) || null;
  useEffect(() => {
    if (!rangeStart) return undefined;
    let active = true;
    async function loadSessions() {
      setSessionsLoading(true);
      setPageError('');
      try {
        const { data, error } = await getSupabase().rpc('trainer_public_sessions', {
          p_slug: business.slug,
          p_from: rangeStart,
          p_through: throughDate,
          p_limit: 200,
        });
        if (error) throw error;
        if (active) setSessions((data || []).filter(session => session.session_mode === 'group'));
      } catch {
        if (active) setPageError('לא ניתן לטעון אימונים זמינים כרגע. נסו לרענן.');
      } finally {
        if (active) setSessionsLoading(false);
      }
    }
    void loadSessions();
    return () => { active = false; };
  }, [business.slug, rangeStart, throughDate, refresh]);

  async function bookSession(event) {
    event.preventDefault();
    if (!selectedSession || saving) return;
    setSaving(true);
    setBookingError('');
    setNotice('');
    try {
      const response = await fetch('/api/trainer/bookings', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({
          slug: business.slug,
          sessionId: selectedSession.session_id,
          customerName: customerName.trim(),
          phone: phone.trim(),
        }),
      });
      const result = await response.json();
      if (result.resultCode === 'BOOKED' && result.managementToken) {
        const url = `${window.location.origin}/manage/trainer/#${result.managementToken}`;
        setManagementUrl(url);
        setNotice('נרשמתם לאימון. שמרו את קישור ניהול ההרשמה.');
        setCustomerName('');
        setPhone('');
        setSelectedSessionId('');
        setRefresh(value => value + 1);
        return;
      }
      if (result.resultCode === 'SESSION_FULL' || result.resultCode === 'SESSION_UNAVAILABLE'
          || result.resultCode === 'SESSION_CONFLICT') {
        setSelectedSessionId('');
        setRefresh(value => value + 1);
      }
      setBookingError(messageForBookingResult(result.resultCode));
    } catch {
      setBookingError('שירות ההרשמה אינו זמין כרגע. נסו שוב.');
    } finally {
      setSaving(false);
    }
  }

  async function submitFitnessDemand(event) {
    event.preventDefault();
    if (!demandName.trim() || !demandPhone.trim() || !demandConsent) {
      setBookingError('יש למלא שם, טלפון ולהסכים לקבלת פנייה.');
      return;
    }
    const token = Array.from(crypto.getRandomValues(new Uint8Array(32)), byte => byte.toString(16).padStart(2,'0')).join('');
    try {
      const response = await fetch('/api/growth/demand', {
        method:'POST', headers:{'content-type':'application/json'}, cache:'no-store',
        body:JSON.stringify({ slug: business.slug, sessionId: selectedSession?.session_id || null,
          customerName:demandName, phone:demandPhone, preferredDates:[rangeStart],
          communicationPreference:'whatsapp', consent:true, offerConsent:demandOfferConsent, managementToken:token }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'לא ניתן לשמור את הבקשה.');
      setNotice('בקשת הכיתה נשמרה. הבקשה אינה קובעת הרשמה.');
      setDemandName(''); setDemandPhone(''); setDemandConsent(false); setDemandOfferConsent(false);
    } catch(error) {
      setBookingError(error instanceof Error ? error.message : 'לא ניתן לשמור את הבקשה.');
    }
  }

  async function copyManagementUrl() {
    try {
      await navigator.clipboard.writeText(managementUrl);
      setCopied(true);
    } catch {
      setBookingError('לא ניתן להעתיק את הקישור.');
    }
  }

  const sessionsByDate = useMemo(() => {
    const grouped = new Map();
    for (const session of sessions) {
      const rows = grouped.get(session.session_date) || [];
      rows.push(session);
      grouped.set(session.session_date, rows);
    }
    return Array.from(grouped.entries()).sort((a, b) => a[0].localeCompare(b[0]));
  }, [sessions]);

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="min-h-svh bg-[#f5f3ed] px-4 py-7 text-[#283632] sm:px-7 sm:py-10">
      <div className="mx-auto max-w-5xl">
        <header className="mb-7 border-b border-[#d9dfd4] pb-5">
          <p className="text-xs font-semibold text-[#587067]">אימוני סטודיו קבוצתיים</p>
          <h1 className="mt-1 text-2xl font-semibold text-[#243932]">{business.business_name}</h1>
          <p className="mt-1 text-sm text-[#64756e]">בחירת אימון והרשמה למקום פנוי</p>
        </header>
        {pageError && <p role="alert" className="mb-4 rounded-lg border border-[#dfc0b9] bg-[#fff4f0] p-3 text-sm text-[#7b3540]">{pageError}</p>}
        {notice && (
          <section role="status" className="mb-5 rounded-lg border border-[#bfd0c2] bg-[#f2f7f0] p-4 text-sm text-[#315145]">
            <p>{notice}</p>
            {managementUrl && <div className="mt-3 flex flex-wrap items-center gap-2">
              <a href={managementUrl} dir="ltr" referrerPolicy="no-referrer" className="max-w-full break-all text-xs underline">קישור לביטול הרשמה</a>
              <button type="button" onClick={copyManagementUrl} className="rounded-md border border-[#a8bca9] bg-white px-3 py-2 text-xs">{copied ? 'הועתק ✓' : 'העתקת הקישור'}</button>
            </div>}
          </section>
        )}
        <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_21rem]">
          <section>
            <div className="mb-3 flex items-center justify-between gap-3">
              <div><h2 className="text-lg font-semibold">אימונים קרובים</h2><p className="mt-1 text-xs text-[#718078]">{rangeStart ? `${formatDate(rangeStart)} – ${formatDate(throughDate, { day: 'numeric', month: 'long' })}` : ''}</p></div>
              <div className="flex gap-2">
                <button type="button" disabled={!rangeStart || rangeStart <= dateKeyInJerusalem()} onClick={() => setRangeStart(value => value ? shiftDateKey(value, -30) : '')} className="rounded-md border border-[#c8d1c8] bg-white px-3 py-2 text-sm disabled:opacity-40">הקודם</button>
                <button type="button" disabled={!rangeStart} onClick={() => setRangeStart(value => value ? shiftDateKey(value, 30) : '')} className="rounded-md border border-[#c8d1c8] bg-white px-3 py-2 text-sm disabled:opacity-40">הבא</button>
              </div>
            </div>
            {sessionsLoading ? <p role="status" className="py-8 text-sm text-[#687770]">טוען אימונים...</p> : sessions.length === 0 ? (
              <div className="rounded-lg border border-dashed border-[#bdc9bf] bg-white/70 p-6">
                <p className="text-center text-sm text-[#687770]">אין אימונים פתוחים להרשמה בטווח הזה.</p>
                <form onSubmit={submitFitnessDemand} className="mt-4 space-y-3">
                  <p className="text-xs leading-5 text-[#718078]">השאירו בקשה לכיתה מתאימה. הבקשה אינה קובעת מקום אוטומטית.</p>
                  <input required maxLength={80} value={demandName} onChange={event=>setDemandName(event.target.value)} placeholder="שם מלא" className="w-full rounded-lg border border-[#d8c8bd] px-3 py-2 text-sm" />
                  <input required dir="ltr" value={demandPhone} onChange={event=>setDemandPhone(event.target.value)} placeholder="050-0000000" className="w-full rounded-lg border border-[#d8c8bd] px-3 py-2 text-left text-sm" />
                  <label className="flex items-start gap-2 text-xs"><input type="checkbox" checked={demandConsent} onChange={event=>setDemandConsent(event.target.checked)} /><span>אני מאשר/ת לעסק ליצור קשר בנושא בקשת הכיתה.</span></label>
                  <label className="flex items-start gap-2 text-xs"><input type="checkbox" checked={demandOfferConsent} onChange={event=>setDemandOfferConsent(event.target.checked)} /><span>אני מאשר/ת לקבל הצעות זמינות מפורשות לכיתה שהתפנה.</span></label>
                  <button type="submit" disabled={!demandConsent} className="w-full rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">שליחת בקשת כיתה</button>
                </form>
              </div>
            ) : (
              <div className="space-y-4">
                {sessionsByDate.map(([date, rows]) => <section key={date}>
                  <h3 className="mb-2 text-sm font-semibold text-[#4d6258]">{formatDate(date)}</h3>
                  <div className="divide-y divide-[#e3e8e0] overflow-hidden rounded-lg border border-[#dbe1d8] bg-white">
                    {rows.map(session => {
                      const selected = selectedSessionId === session.session_id;
                      const full = Number(session.available_seats) <= 0;
                      return <button key={session.session_id} type="button" aria-pressed={selected} disabled={full} onClick={() => { setSelectedSessionId(session.session_id); setBookingError(''); }} className={`grid w-full grid-cols-[4.5rem_minmax(0,1fr)_auto] items-center gap-3 px-3 py-3 text-right hover:bg-[#f7f9f5] disabled:cursor-not-allowed disabled:opacity-60 ${selected ? 'bg-[#eef4ed]' : ''}`}>
                        <span className="text-sm font-semibold tabular-nums text-[#315145]">{formatTime(session.start_time)}</span>
                        <span className="min-w-0">
                          <span className="block truncate text-sm font-medium">{session.service_name}</span>
                          <span className="mt-1 block text-xs text-[#718078]">{sessionModeLabel(session.session_mode)} · {session.available_seats} מקומות פנויים · {formatPrice(session.price)}</span>
                        </span>
                        <span className={`rounded-full px-2 py-1 text-[11px] ${full ? 'bg-[#eef0ec] text-[#66716a]' : 'bg-[#edf4eb] text-[#426147]'}`}>{full ? 'מלא' : 'בחירה'}</span>
                      </button>;
                    })}
                  </div>
                </section>)}
              </div>
            )}
          </section>

          <section className="rounded-lg border border-[#d9e0d7] bg-white p-4 sm:p-5">
            <h2 className="text-base font-semibold">הרשמה לאימון</h2>
            {selectedSession ? <>
              <div className="mt-3 rounded-md bg-[#f3f6f1] p-3 text-sm">
                <p className="font-medium">{selectedSession.service_name}</p>
                <p className="mt-1 text-xs text-[#687770]">{formatDate(selectedSession.session_date)} · {formatTime(selectedSession.start_time)} · {sessionModeLabel(selectedSession.session_mode)}</p>
                <p className="mt-1 text-xs text-[#687770]">{selectedSession.available_seats} מקומות פנויים · {formatPrice(selectedSession.price)}</p>
              </div>
              <form onSubmit={bookSession} className="mt-4 space-y-3">
                <label className="block text-xs font-medium">שם מלא<input required maxLength={80} autoComplete="name" value={customerName} onChange={event => setCustomerName(event.target.value)} className="mt-1 w-full rounded-lg border border-[#d8c8bd] bg-white px-3 py-2 text-sm outline-none focus:border-[#7b3b51] focus:ring-2 focus:ring-[#ead8dd]" /></label>
                <label className="block text-xs font-medium">טלפון נייד<input required type="tel" inputMode="tel" autoComplete="tel" dir="ltr" value={phone} onChange={event => setPhone(event.target.value)} placeholder="050-0000000" className="mt-1 w-full rounded-lg border border-[#d8c8bd] bg-white px-3 py-2 text-left text-sm outline-none focus:border-[#7b3b51] focus:ring-2 focus:ring-[#ead8dd]" /></label>
                {bookingError && <p role="alert" className="rounded-md bg-[#fff4f0] p-2.5 text-xs text-[#7b3540]">{bookingError}</p>}
                <button type="submit" disabled={saving || Number(selectedSession.available_seats) <= 0} className="w-full rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{saving ? 'שולח הרשמה...' : 'הרשמה לאימון'}</button>
              </form>
            </> : <p className="mt-3 text-sm leading-6 text-[#718078]">בחרו אימון מהרשימה כדי לראות פרטים ולהירשם.</p>}
          </section>
        </div>
        {services.length > 0 && <details className="mt-8 rounded-lg border border-[#d9e0d7] bg-white p-4">
          <summary className="cursor-pointer text-sm font-semibold">שירותי העסק</summary>
          <ul className="mt-2 divide-y divide-[#e3e8e0]">{services.map(service => <li key={service.id} className="flex items-center justify-between gap-4 py-2 text-sm"><span>{service.name}</span><span className="text-xs text-[#718078]">{service.duration_minutes} דקות · {formatPrice(service.price)}</span></li>)}</ul>
        </details>}
      </div>
    </main>
  );
}