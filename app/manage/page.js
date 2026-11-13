'use client';

import { useCallback, useEffect, useRef, useState } from 'react';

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
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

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
  }, []);

  useEffect(() => {
    let active = true;
    const managementToken = window.location.hash.slice(1);
    tokenRef.current = managementToken;

    void (async () => {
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
      setNotice('התור בוטל. פרטי התור נשמרו אצל העסק.');
      await loadAppointment(tokenRef.current);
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