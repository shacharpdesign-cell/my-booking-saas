'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import PwaCustomerPushControls from '../ui/PwaCustomerPushControls';

function formatAppointmentTime(value) {
  return new Intl.DateTimeFormat('he-IL', {
    weekday: 'long', day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit',
    timeZone: 'Asia/Jerusalem',
  }).format(new Date(value));
}

export default function CustomerAppointmentManagement() {
  const tokenRef = useRef('');
  const [appointment, setAppointment] = useState(null);
  const [reason, setReason] = useState('');
  const [rescheduleOpen, setRescheduleOpen] = useState(false);
  const [rescheduleDate, setRescheduleDate] = useState('');
  const [rescheduleTime, setRescheduleTime] = useState('');
  const [rescheduleAlternatives, setRescheduleAlternatives] = useState([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [attendanceStatus, setAttendanceStatus] = useState('unavailable');
  const [managementToken,setManagementToken] = useState('');

  const loadAppointment = useCallback(async managementToken => {
    const response = await fetch('/api/booking-management', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      cache: 'no-store',
      body: JSON.stringify({ action: 'lookup', token: managementToken }),
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error || 'לא ניתן לטעון את פרטי התור.');
    setAppointment(result);
    const attendanceResponse = await fetch('/api/booking-management', {
      method: 'POST', headers: { 'content-type': 'application/json' }, cache: 'no-store',
      body: JSON.stringify({ action: 'attendance_status', token: managementToken }),
    });
    if (attendanceResponse.ok) {
      const attendance = await attendanceResponse.json();
      setAttendanceStatus(attendance.status || 'unavailable');
    }
  }, []);

  useEffect(() => {
    let active = true;
    const managementToken = window.location.hash.slice(1);
    const pushSubscriptionId=new URLSearchParams(window.location.search).get('push');
    tokenRef.current = managementToken;
    queueMicrotask(() => setManagementToken(managementToken));

    void (async () => {
      if(pushSubscriptionId){
        const response=await fetch('/api/customer-push/resolve-click',{method:'POST',headers:{'content-type':'application/json'},credentials:'same-origin',cache:'no-store',body:JSON.stringify({subscriptionId:pushSubscriptionId})});
        const result=await response.json();
        if(!response.ok)throw new Error(result.error||'קישור ההתראה אינו פעיל. יש לפתוח את הקישור המקורי שקיבלת.');
        if(result.kind==='appointment'){setAppointment(result.appointment);setAttendanceStatus(result.appointment.attendance_status||'unavailable');return}
        throw new Error('הצעת המתנה זמינה. יש לפתוח את הקישור המאובטח שקיבלת להשלים אישור.');
      }
      if (!/^[0-9a-f]{64}$/.test(managementToken)) {
        throw new Error('קישור הניהול חסר או אינו תקין. יש לפתוח את הקישור המלא שקיבלת לאחר קביעת התור.');
      }
      await loadAppointment(managementToken);
    })()
      .catch(loadError => {
        if (active) setError(loadError instanceof Error ? loadError.message : 'לא ניתן לטעון את פרטי התור.');
      })
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
  }, [loadAppointment]);

  async function loadRescheduleAlternatives(date) {
    setRescheduleDate(date);
    setRescheduleTime('');
    setRescheduleAlternatives([]);
    if (!date || !tokenRef.current) return;
    try {
      const response = await fetch('/api/booking-management', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({ action: 'alternatives', token: tokenRef.current, localDate: date }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'לא ניתן לטעון חלופות.');
      setRescheduleAlternatives(result.alternatives || []);
    } catch (loadError) {
      setError(loadError instanceof Error ? loadError.message : 'לא ניתן לטעון חלופות.');
    }
  }

  async function confirmAttendance() {
    if (!tokenRef.current || saving) return;
    setSaving(true); setError(''); setNotice('');
    try {
      const response = await fetch('/api/booking-management', {
        method: 'POST', headers: { 'content-type': 'application/json' }, cache: 'no-store',
        body: JSON.stringify({ action: 'confirm_attendance', token: tokenRef.current }),
      });
      const result = await response.json();
      if (!response.ok || !['CONFIRMED'].includes(result.resultCode)) {
        throw new Error(result.resultCode === 'EXPIRED' ? 'קישור אישור הנוכחות פג תוקפו.' : result.resultCode === 'INVALIDATED' ? 'אישור הנוכחות אינו פעיל לתור הזה.' : 'לא ניתן לאשר נוכחות כרגע.');
      }
      setAttendanceStatus('confirmed');
      setNotice('אישור הנוכחות נשמר. תודה!');
    } catch (confirmationError) {
      setError(confirmationError instanceof Error ? confirmationError.message : 'לא ניתן לאשר נוכחות כרגע.');
    } finally { setSaving(false); }
  }

  async function rescheduleAppointment(event) {
    event.preventDefault();
    if (!tokenRef.current || !rescheduleDate || !rescheduleTime || saving) return;
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const response = await fetch('/api/booking-management', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({ action: 'reschedule', token: tokenRef.current, localDate: rescheduleDate, localStart: rescheduleTime }),
      });
      const result = await response.json();
      if (!response.ok || result.resultCode !== 'RESCHEDULED') {
        throw new Error(result.resultCode === 'SLOT_CONFLICT'
          ? 'המועד כבר תפוס. המועד המקורי נשמר.'
          : result.resultCode === 'RESCHEDULE_WINDOW_CLOSED'
            ? 'חלון שינוי המועד הסתיים. המועד המקורי נשמר.'
            : 'לא ניתן לשנות את המועד כרגע. המועד המקורי נשמר.');
      }
      await loadAppointment(tokenRef.current);
      setRescheduleOpen(false);
      setRescheduleAlternatives([]);
      setRescheduleTime('');
      setNotice('המועד שונה בהצלחה. פרטי התור עודכנו.');
    } catch (rescheduleError) {
      setRescheduleAlternatives([]);
      setError(rescheduleError instanceof Error ? rescheduleError.message : 'לא ניתן לשנות את המועד. המועד המקורי נשמר.');
    } finally {
      setSaving(false);
    }
  }

  async function cancelAppointment(event) {
    event.preventDefault();
    if (!tokenRef.current || !appointment?.can_cancel || saving) return;
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const response = await fetch('/api/booking-management', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({ action: 'cancel', token: tokenRef.current, reason }),
      });
      const result = await response.json();
      if (!response.ok) {
        throw new Error(result.resultCode === 'CANCELLATION_WINDOW_CLOSED'
          ? 'מועד הביטול האחרון עבר לפי מדיניות העסק.'
          : result.error || 'לא ניתן לבטל את התור.');
      }
      if (result.resultCode !== 'CANCELLED') {
        throw new Error('לא ניתן לבטל את התור כרגע.');
      }
      setAppointment(current => current ? { ...current, status: 'cancelled', can_cancel: false } : current);
      setAttendanceStatus('cancelled');
      tokenRef.current = '';
      setManagementToken('');
      window.history.replaceState(null, '', `${window.location.pathname}${window.location.search}`);
      setNotice('התור בוטל. פרטי התור נשמרו אצל העסק.');
    } catch (cancelError) {
      setError(cancelError instanceof Error ? cancelError.message : 'לא ניתן לבטל את התור כרגע.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="relative flex min-h-svh items-center justify-center overflow-hidden bg-[#f7f2ee] px-4 py-10 text-[#38252b]">
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-[radial-gradient(ellipse_at_5%_0%,rgba(223,197,184,0.35),transparent_34%),radial-gradient(ellipse_at_95%_75%,rgba(225,210,192,0.24),transparent_30%)]" />
      <section className="relative w-full max-w-lg overflow-hidden rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 shadow-[0_18px_46px_rgba(69,32,43,0.10)]">
        <div className="h-1 bg-gradient-to-l from-[#5a2439] via-[#ead8ca] to-[#ad8262]" />
        <div className="p-5 sm:p-7">
          <p className="text-[0.625rem] font-semibold tracking-[0.14em] text-[#755f64]">ניהול תור</p>
          <h1 className="mt-1 text-xl font-semibold text-[#4c2031]">פרטי התור שלך</h1>

          {loading && <p role="status" className="mt-5 rounded-xl bg-[#faf6f2] px-4 py-3 text-sm text-[#806d70]">טוענים את פרטי התור...</p>}
          {error && <p role="alert" className="mt-5 rounded-xl border border-[#e7c8c3] bg-[#fff5f2] px-4 py-3 text-sm leading-6 text-[#843e47]">{error}</p>}
          {notice && <p role="status" className="mt-5 rounded-xl border border-[#d9e5d8] bg-[#f5f8f2] px-4 py-3 text-sm text-[#48634b]">{notice}</p>}

          {appointment && (
            <>
              <dl className="mt-5 space-y-3 rounded-xl border border-[#eadbd2] bg-white p-4">
                <div className="flex items-start justify-between gap-4">
                  <dt className="text-xs text-[#755f64]">עסק</dt>
                  <dd className="text-left text-sm font-semibold text-[#4b2733]">{appointment.business_name}</dd>
                </div>
                <div className="flex items-start justify-between gap-4">
                  <dt className="text-xs text-[#755f64]">שירות</dt>
                  <dd className="text-left text-sm font-semibold text-[#4b2733]">{appointment.service_name}</dd>
                </div>
                <div className="flex items-start justify-between gap-4">
                  <dt className="text-xs text-[#755f64]">מועד</dt>
                  <dd className="text-left text-sm font-medium text-[#4b2733]">{formatAppointmentTime(appointment.start_time)}</dd>
                </div>
                <div className="flex items-start justify-between gap-4">
                  <dt className="text-xs text-[#755f64]">סטטוס</dt>
                  <dd className="text-left text-sm font-semibold text-[#4b2733]">{appointment.status === 'cancelled' ? 'בוטל' : appointment.status === 'scheduled' ? 'מתוכנן' : appointment.status === 'completed' ? 'הושלם' : appointment.status === 'no_show' || appointment.status === 'noshow' ? 'לא הגיע/ה' : 'סטטוס לא ידוע'}</dd>
                </div>
              </dl>

              {appointment.status === 'scheduled' && attendanceStatus !== 'unavailable' && (
                <div className="mt-5 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4">
                  <p className="text-xs font-semibold text-[#755f64]">אישור נוכחות</p>
                  <p className="mt-1 text-sm font-semibold text-[#4c2031]">{attendanceStatus === 'confirmed' ? 'אישור הנוכחות נקלט' : attendanceStatus === 'awaiting_confirmation' ? 'ממתין לאישור' : attendanceStatus === 'cancelled' ? 'התור בוטל' : 'הקישור אינו זמין'}</p>
                  {attendanceStatus === 'awaiting_confirmation' && <button type="button" onClick={confirmAttendance} disabled={saving} className="mt-3 min-h-11 w-full rounded-xl bg-[#315145] px-4 py-3 text-sm font-semibold text-white disabled:opacity-50">אישור הגעה לתור</button>}
                </div>
              )}

              {appointment.status === 'scheduled' && managementToken&&<PwaCustomerPushControls managementToken={managementToken} />}

              {appointment.status === 'scheduled' && (
                <div className="mt-5">
                  <button type="button" onClick={() => { setRescheduleOpen((value) => !value); setError(''); setNotice(''); }} className="min-h-11 w-full rounded-xl border border-[#d9c8bd] bg-white px-4 py-3 text-sm font-semibold text-[#603143]">שינוי מועד התור</button>
                  {rescheduleOpen && (
                    <form onSubmit={rescheduleAppointment} className="mt-3 space-y-3 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4">
                      <label className="grid gap-1.5 text-xs font-semibold">תאריך חלופי
                        <input type="date" required value={rescheduleDate} onChange={(event) => loadRescheduleAlternatives(event.target.value)} className="min-h-12 rounded-xl border border-[#d9c8bd] bg-white px-3 py-3 text-sm" />
                      </label>
                      {rescheduleAlternatives.length > 0 && <fieldset><legend className="mb-2 text-xs font-semibold">שעות חלופיות</legend><div className="grid grid-cols-3 gap-2">{rescheduleAlternatives.map((time) => <button key={time} type="button" aria-pressed={rescheduleTime === time} onClick={() => setRescheduleTime(time)} className={`min-h-11 rounded-lg border px-2 py-2 text-sm tabular-nums ${rescheduleTime === time ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#d9c8bd] bg-white'}`}>{time}</button>)}</div></fieldset>}
                      {rescheduleDate && rescheduleAlternatives.length === 0 && <p role="status" className="text-xs text-[#806d70]">אין חלופות זמינות בתאריך הזה.</p>}
                      <button type="submit" disabled={saving || !rescheduleTime} className="min-h-11 w-full rounded-xl bg-[#5a2439] px-4 py-3 text-sm font-semibold text-white disabled:opacity-50">{saving ? 'שומרים...' : 'אישור שינוי המועד'}</button>
                    </form>
                  )}
                </div>
              )}

              {appointment.status === 'scheduled' && appointment.can_cancel && (
                <form onSubmit={cancelAppointment} className="mt-5 space-y-4">
                  <label className="block space-y-1.5">
                    <span className="block text-xs font-medium text-[#6e595d]">סיבת ביטול (לא חובה)</span>
                    <textarea value={reason} onChange={event => setReason(event.target.value)} maxLength={500} rows={3} className="w-full resize-y rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="אפשר להשאיר ריק" />
                  </label>
                  <button type="submit" disabled={saving} className="min-h-11 w-full rounded-xl border border-[#e4c8c3] bg-[#fff8f6] px-4 py-3 text-sm font-semibold text-[#8a4650] transition hover:bg-[#fdf1ee] disabled:cursor-wait disabled:opacity-60">
                    {saving ? 'מבטלים...' : 'ביטול התור'}
                  </button>
                  <p className="text-[0.6875rem] leading-5 text-[#755f64]">אפשר לבטל עד {appointment.cancellation_notice_hours} שעות לפני התור.</p>
                </form>
              )}
              {appointment.status === 'scheduled' && !appointment.can_cancel && (
                <p className="mt-5 rounded-xl bg-[#faf6f2] px-4 py-3 text-xs leading-5 text-[#806d70]">חלון הביטול הסתיים לפי מדיניות העסק. אפשר לפנות ישירות לעסק לבירור.</p>
              )}
            </>
          )}
        </div>
      </section>
    </main>
  );
}