'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { getSupabase } from '../../lib/supabase';
import { BUSINESS_TYPES } from '../../lib/businessModules.mjs';
import { BUSINESS_STATUSES } from '../../lib/platformAdmin.mjs';

const emptyForm = { ownerEmail: '', businessName: '', slug: '', businessType: BUSINESS_TYPES.BARBER };

export default function PlatformAdminPage() {
  const router = useRouter();
  const [accessToken, setAccessToken] = useState('');
  const [businesses, setBusinesses] = useState([]);
  const [form, setForm] = useState(emptyForm);
  const [recoveryUserId, setRecoveryUserId] = useState('');
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [changingBusinessId, setChangingBusinessId] = useState('');
  const [recoveryInvite, setRecoveryInvite] = useState(null);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const [billingOverview, setBillingOverview] = useState({});
  const [billingBusinesses, setBillingBusinesses] = useState([]);
  const [billingSearch, setBillingSearch] = useState('');
  const [billingHealth, setBillingHealth] = useState(null);
  const [manualPayment, setManualPayment] = useState({ profileId:'', amountMinor:'', period:'', note:'' });
  const [recordingPayment, setRecordingPayment] = useState(false);

  useEffect(() => {
    let active = true;
    const supabase = getSupabase();

    async function loadAdminBusinesses(token) {
      setLoading(true);
      setBusinesses([]);
      setError('');
      if (!token) {
        setAccessToken('');
        setLoading(false);
        router.replace('/');
        return;
      }
      setAccessToken(token);
      try {
        const response = await fetch('/api/admin/businesses', {
          headers: { Authorization: `Bearer ${token}` },
          cache: 'no-store',
        });
        const result = await response.json();
        if (!response.ok) throw new Error(result.error || 'לא ניתן לטעון את רשימת העסקים.');
        if (active) setBusinesses(result.businesses || []);
        const billingResponse = await fetch('/api/admin/businesses?action=billing', {
          headers:{ Authorization:`Bearer ${token}` }, cache:'no-store',
        });
        const billingResult = await billingResponse.json();
        if (billingResponse.ok && active) {
          setBillingOverview(billingResult.overview || {});
          setBillingBusinesses(billingResult.businesses || []);
        }
        const healthResponse = await fetch('/api/admin/businesses?action=billing-health', { headers:{ Authorization:`Bearer ${token}` }, cache:'no-store' });
        const healthResult = await healthResponse.json();
        if (active) setBillingHealth(healthResult);
      } catch (loadError) {
        if (active) setError(loadError instanceof Error ? loadError.message : 'לא ניתן לטעון את רשימת העסקים.');
      } finally {
        if (active) setLoading(false);
      }
    }

    void supabase.auth.getSession().then(({ data: { session } }) => {
      if (active) void loadAdminBusinesses(session?.access_token || '');
    });
    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => {
      if (active) void loadAdminBusinesses(session?.access_token || '');
    });

    return () => {
      active = false;
      subscription.unsubscribe();
    };
  }, [router]);

  async function submitInvitationRequest(payload, ownerUserId = '') {
    if (!accessToken || saving) return;
    setSaving(true);
    setError('');
    setMessage('');
    try {
      const response = await fetch('/api/admin/businesses', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'content-type': 'application/json',
        },
        cache: 'no-store',
        body: JSON.stringify({ ...payload, ...(ownerUserId ? { ownerUserId } : {}) }),
      });
      const result = await response.json();
      if (!response.ok) {
        if (result.invitationSent === true && result.ownerUserId) {
          setRecoveryInvite({ ownerEmail: payload.ownerEmail.trim().toLowerCase(), ownerUserId: result.ownerUserId });
          setMessage('ההזמנה נשלחה, אך יצירת העסק לא הושלמה. ניתן להשלים את העסק עבור ההזמנה הקיימת.');
        }
        throw new Error(result.error || 'לא ניתן ליצור את העסק.');
      }
      setMessage('ההזמנה נשלחה. העסק נוצר כשהסטטוס מושהה.');
      setForm(emptyForm);
      setRecoveryUserId('');
      setRecoveryInvite(null);
      const listResponse = await fetch('/api/admin/businesses', {
        headers: { Authorization: `Bearer ${accessToken}` },
        cache: 'no-store',
      });
      const listResult = await listResponse.json();
      if (listResponse.ok) setBusinesses(listResult.businesses || []);
    } catch (submitError) {
      setError(submitError instanceof Error ? submitError.message : 'לא ניתן ליצור את העסק.');
    } finally {
      setSaving(false);
    }
  }

  function submitInvitation(event) {
    event.preventDefault();
    const ownerEmail = form.ownerEmail.trim().toLowerCase();
    const ownerUserId = recoveryInvite?.ownerEmail === ownerEmail
      ? recoveryInvite.ownerUserId
      : recoveryUserId.trim();
    void submitInvitationRequest(form, ownerUserId);
  }

  function retryInvitationRecovery() {
    if (!recoveryInvite) return;
    void submitInvitationRequest({ ...form, ownerEmail: recoveryInvite.ownerEmail }, recoveryInvite.ownerUserId);
  }

  async function recordManualPayment(event) {
    event.preventDefault();
    if (!accessToken || recordingPayment) return;
    setRecordingPayment(true);
    setError('');
    setMessage('');
    try {
      const amountMinor = Number(manualPayment.amountMinor);
      const response = await fetch('/api/admin/businesses', {
        method:'POST',
        headers:{ Authorization:`Bearer ${accessToken}`, 'content-type':'application/json' },
        cache:'no-store',
        body:JSON.stringify({
          action:'manual-payment',
          profileId:manualPayment.profileId,
          amountMinor:Number.isSafeInteger(amountMinor) ? amountMinor : -1,
          currency:'ILS',
          period:manualPayment.period,
          note:manualPayment.note,
        }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'לא ניתן לרשום תשלום ידני.');
      setMessage('תשלום ידני אומת ונרשם עם יומן ביקורת.');
      setManualPayment({ profileId:'', amountMinor:'', period:'', note:'' });
    } catch (manualError) {
      setError(manualError instanceof Error ? manualError.message : 'לא ניתן לרשום תשלום ידני.');
    } finally {
      setRecordingPayment(false);
    }
  }

  async function updateBusinessStatus(business) {
    if (!accessToken || changingBusinessId) return;
    const businessStatus = business.business_status === BUSINESS_STATUSES.ACTIVE
      ? BUSINESS_STATUSES.SUSPENDED
      : BUSINESS_STATUSES.ACTIVE;
    setChangingBusinessId(business.id);
    setError('');
    setMessage('');
    try {
      const response = await fetch('/api/admin/businesses', {
        method: 'PATCH',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'content-type': 'application/json',
        },
        cache: 'no-store',
        body: JSON.stringify({ businessId: business.id, businessStatus }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'לא ניתן לשנות את סטטוס העסק.');
      setBusinesses(current => current.map(item => item.id === business.id
        ? { ...item, business_status: result.businessStatus }
        : item));
    } catch (statusError) {
      setError(statusError instanceof Error ? statusError.message : 'לא ניתן לשנות את סטטוס העסק.');
    } finally {
      setChangingBusinessId('');
    }
  }

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="min-h-svh bg-[#f7f2ee] px-4 py-8 text-[#38252b] sm:px-7">
      <div className="mx-auto max-w-6xl">
        <header className="mb-8 flex flex-wrap items-end justify-between gap-4 border-b border-[#e8d8ce] pb-5">
          <div>
            <p className="mb-1 text-xs font-semibold text-[#755f64]">MyBooking · פלטפורמה</p>
            <h1 className="text-2xl font-semibold text-[#4c2031]">ניהול עסקים</h1>
          </div>
          <Link href="/" className="text-sm font-medium text-[#603143] underline underline-offset-4">חזרה להתחברות</Link>
        </header>

        {error && <p role="alert" className="mb-5 rounded-lg border border-[#e7c8c3] bg-[#fff5f2] px-4 py-3 text-sm text-[#843e47]">{error}</p>}
        {message && <p role="status" className="mb-5 rounded-lg border border-[#d9e5d8] bg-[#f5f8f2] px-4 py-3 text-sm text-[#48634b]">{message}</p>}

        <section className="mb-7 grid grid-cols-2 gap-3 border-b border-[#e8d8ce] pb-7 md:grid-cols-5" aria-label="חיוב ותשלומים">
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">מנויים פעילים</p><p className="mt-1 text-2xl font-semibold text-[#48634b]">{billingOverview.activeSubscriptions ?? 0}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">במבחן</p><p className="mt-1 text-2xl font-semibold">{billingOverview.trialSubscriptions ?? 0}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">ממתינים לתשלום</p><p className="mt-1 text-2xl font-semibold text-[#843e47]">{billingOverview.awaitingPayment ?? 0}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">תשלומים שנכשלו</p><p className="mt-1 text-2xl font-semibold text-[#843e47]">{billingOverview.failedPayments ?? 0}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">Morning</p><p className="mt-1 text-sm font-semibold">{billingHealth?.disabled ? 'מנוטרל' : billingHealth?.configured ? 'הוגדר' : 'לא הוגדר'} · {billingHealth?.sandbox ? 'Sandbox' : 'Production'}</p></div>
        </section>

        <section className="mb-7 grid grid-cols-2 gap-3 border-b border-[#e8d8ce] pb-7 sm:grid-cols-4" aria-label="תקצירי הכנסות">
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">הכנסה חוזרת צפויה לחודש</p><p className="mt-1 text-xl font-semibold">{(billingOverview.expectedMonthlyRecurringRevenueMinor ?? 0)/100} ILS</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">הכנסה מאומתת התקבלה</p><p className="mt-1 text-xl font-semibold text-[#48634b]">{(billingOverview.verifiedReceivedRevenueMinor ?? 0)/100} ILS</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">יתרות פתוחות</p><p className="mt-1 text-xl font-semibold text-[#843e47]">{(billingOverview.outstandingBalancesMinor ?? 0)/100} ILS</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">חיבור Morning</p><p className="mt-1 text-sm font-semibold">{billingHealth?.connected ? 'מחובר' : billingHealth?.configured ? 'הוגדר, לא מאומת' : 'מנוטרל / לא הוגדר'}</p></div>
        </section>

        <section className="mb-9 border-b border-[#e8d8ce] pb-8" aria-label="מדריך חיוב">
          <div className="mb-4 flex flex-wrap items-end justify-between gap-3"><div><h2 className="mb-1 text-base font-semibold text-[#4c2031]">מדריך חיוב ומנויים</h2><p className="text-xs text-[#806d70]">אין מחירים מסחריים מוגדרים. תשלומים ידניים מאומתים ורשומים ביומן ביקורת בלבד.</p></div><input aria-label="חיפוש עסק לחיוב" value={billingSearch} onChange={event=>setBillingSearch(event.target.value)} className="auth-input w-full max-w-xs" placeholder="חיפוש עסק או כתובת" /></div>
          <div className="mb-4 overflow-x-auto border-y border-[#e8d8ce]"><table className="w-full min-w-[760px] border-collapse text-right text-sm"><thead><tr className="border-b border-[#e8d8ce] text-xs text-[#806d70]"><th className="px-3 py-3 font-medium">עסק</th><th className="px-3 py-3 font-medium">ענף</th><th className="px-3 py-3 font-medium">מנוי</th><th className="px-3 py-3 font-medium">תשלום</th><th className="px-3 py-3 font-medium">חידוש</th><th className="px-3 py-3 font-medium">סכום חודשי</th></tr></thead><tbody>{billingBusinesses.filter(item=>{const q=billingSearch.trim().toLower();return !q||item.business_name?.toLower().includes(q)||item.slug?.toLower().includes(q)}).map(item=><tr key={item.id} className="border-b border-[#f0e5de]"><td className="px-3 py-3 font-medium">{item.business_name}</td><td className="px-3 py-3">{item.business_type}</td><td className="px-3 py-3">{item.subscription_status}</td><td className="px-3 py-3">{item.provider_subscription_ref?'מורנינג':'ממתין / ידני'}</td><td className="px-3 py-3">{item.next_payment_date||'—'}</td><td className="px-3 py-3">{(item.monthly_amount_minor||0)/100} ILS</td></tr>)}</tbody></table></div>
          <form onSubmit={recordManualPayment} className="grid gap-3 rounded-lg border border-[#eadbd2] bg-white p-4 sm:grid-cols-2 lg:grid-cols-5"><label className="grid gap-1 text-xs font-semibold">עסק<input required aria-label="מזהה עסק לתשלום ידני" value={manualPayment.profileId} onChange={event=>setManualPayment(current=>({...current,profileId:event.target.value}))} className="auth-input text-left" dir="ltr" /></label><label className="grid gap-1 text-xs font-semibold">סכום בדקו<input required type="number" min="0" step="1" value={manualPayment.amountMinor} onChange={event=>setManualPayment(current=>({...current,amountMinor:event.target.value}))} className="auth-input text-left" dir="ltr" /></label><label className="grid gap-1 text-xs font-semibold">תקופת חיוב<input required pattern="\\d{4}-\\d{2}" placeholder="2026-12" value={manualPayment.period} onChange={event=>setManualPayment(current=>({...current,period:event.target.value}))} className="auth-input text-left" dir="ltr" /></label><label className="grid gap-1 text-xs font-semibold sm:col-span-2">הערה ביקורתית<input required minLength={3} maxLength={1000} value={manualPayment.note} onChange={event=>setManualPayment(current=>({...current,note:event.target.value}))} className="auth-input" /></label><button type="submit" disabled={recordingPayment||loading} className="rounded-lg bg-[#552034] px-4 py-3 text-sm font-semibold text-white disabled:opacity-50">{recordingPayment?'רושם...':'רישום תשלום ידני מאומת'}</button></form>
        </section>

        <section className="mb-7 grid grid-cols-2 gap-3 border-b border-[#e8d8ce] pb-7 sm:grid-cols-4" aria-label="סיכום תפעולי">
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">עסקים</p><p className="mt-1 text-2xl font-semibold text-[#4c2031]">{businesses.length}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">פעילים</p><p className="mt-1 text-2xl font-semibold text-[#48634b]">{businesses.filter(business => business.business_status === 'active').length}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">מושהים</p><p className="mt-1 text-2xl font-semibold text-[#843e47]">{businesses.filter(business => business.business_status === 'suspended').length}</p></div>
          <div className="rounded-lg border border-[#eadbd2] bg-white p-4"><p className="text-xs text-[#806d70]">סוגי ענף</p><p className="mt-1 text-2xl font-semibold text-[#765840]">{new Set(businesses.map(business => business.business_type)).size}</p></div>
        </section>

        <section className="mb-9 border-b border-[#e8d8ce] pb-8">
          <h2 className="mb-4 text-base font-semibold text-[#4c2031]">הזמנת בעל/ת עסק</h2>
          <form onSubmit={submitInvitation} className="grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
            <label className="grid gap-1.5 text-xs font-semibold text-[#5c454b]">
              אימייל בעל/ת העסק
              <input required type="email" autoComplete="email" value={form.ownerEmail}
                onChange={event => setForm(current => ({ ...current, ownerEmail: event.target.value }))}
                className="auth-input" />
            </label>
            <label className="grid gap-1.5 text-xs font-semibold text-[#5c454b]">
              שם העסק
              <input required minLength={2} maxLength={120} value={form.businessName}
                onChange={event => setForm(current => ({ ...current, businessName: event.target.value }))}
                className="auth-input" />
            </label>
            <label className="grid gap-1.5 text-xs font-semibold text-[#5c454b]">
              כתובת העסק
              <input required maxLength={63} value={form.slug}
                onChange={event => setForm(current => ({ ...current, slug: event.target.value.toLowerCase().replace(/[^a-z0-9-]/g, '') }))}
                className="auth-input text-left" dir="ltr" />
            </label>
            <label className="grid gap-1.5 text-xs font-semibold text-[#5c454b]">
              סוג העסק
              <select value={form.businessType}
                onChange={event => setForm(current => ({ ...current, businessType: event.target.value }))}
                className="auth-input">
                <option value={BUSINESS_TYPES.BARBER}>מספרה / ברבר</option>
                <option value={BUSINESS_TYPES.BEAUTY}>יופי וקוסמטיקה</option>
                <option value={BUSINESS_TYPES.TRAINER}>סטודיו פיטנס קבוצתי</option>
                <option value={BUSINESS_TYPES.WELLNESS}>רפואה משלימה / הוליסטיקה</option>
              </select>
            </label>
            <label className="grid gap-1.5 text-xs font-semibold text-[#5c454b] sm:col-span-2 lg:col-span-4">
              Auth User ID להשלמת הזמנה קיימת (אופציונלי)
              <input maxLength={36} value={recoveryUserId}
                onChange={event => setRecoveryUserId(event.target.value.trim())}
                className="auth-input text-left" dir="ltr" />
              <span className="font-normal text-[#806d70]">השרת יוודא שהאימייל בחשבון תואם להזמנה. ניתן להשאיר ריק בהזמנה חדשה.</span>
            </label>
            <div className="flex items-end">
              <button type="submit" disabled={saving || loading}
                className="w-full rounded-lg bg-[#552034] px-4 py-3 text-sm font-semibold text-white hover:bg-[#64283e] disabled:cursor-wait disabled:opacity-60">
                {saving ? 'שולח/ת הזמנה...' : 'יצירת עסק ושליחת הזמנה'}
              </button>
            </div>
          </form>
          {recoveryInvite && (
            <div className="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-lg border border-[#e7d8bd] bg-[#fffaf0] px-4 py-3">
              <p className="text-xs leading-5 text-[#725d43]">ההזמנה אל {recoveryInvite.ownerEmail} כבר נשלחה. ניתן לנסות להשלים את יצירת העסק בלי לשלוח הזמנה נוספת.</p>
              <button type="button" onClick={retryInvitationRecovery} disabled={saving}
                className="rounded-lg border border-[#d8c6a9] px-3 py-2 text-xs font-medium text-[#634a2e] hover:bg-white disabled:opacity-50">
                {saving ? 'מנסה שוב...' : 'השלמת יצירת העסק'}
              </button>
            </div>
          )}
          <p className="mt-3 text-xs text-[#806d70]">עסק חדש נוצר במצב מושהה. ניתן להפעיל אותו לאחר השלמת ההגדרה.</p>
        </section>

        <section>
          <div className="mb-4 flex items-baseline justify-between gap-4">
            <h2 className="text-base font-semibold text-[#4c2031]">עסקים</h2>
            <span className="text-xs text-[#806d70]">{businesses.length}</span>
          </div>
          {loading ? <p role="status" className="text-sm text-[#806d70]">טוען...</p> : businesses.length === 0 ? (
            <p className="border-t border-[#e8d8ce] py-5 text-sm text-[#806d70]">אין עסקים להצגה.</p>
          ) : (
            <div className="overflow-x-auto border-y border-[#e8d8ce]">
              <table className="w-full min-w-[620px] border-collapse text-right text-sm">
                <thead>
                  <tr className="border-b border-[#e8d8ce] text-xs text-[#806d70]">
                    <th className="px-3 py-3 font-medium">עסק</th>
                    <th className="px-3 py-3 font-medium">כתובת</th>
                    <th className="px-3 py-3 font-medium">מודול</th>
                    <th className="px-3 py-3 font-medium">סטטוס</th>
                    <th className="px-3 py-3 font-medium"><span className="sr-only">פעולה</span></th>
                  </tr>
                </thead>
                <tbody>
                  {businesses.map(business => (
                    <tr key={business.id} className="border-b border-[#f0e5de] last:border-0">
                      <td className="px-3 py-3 font-medium text-[#4c2031]">{business.business_name}</td>
                      <td className="px-3 py-3 text-[#755f64]" dir="ltr">/{business.slug}</td>
                      <td className="px-3 py-3 text-[#755f64]">{business.business_type === BUSINESS_TYPES.TRAINER ? 'פיטנס קבוצתי' : business.business_type === BUSINESS_TYPES.BEAUTY ? 'יופי וקוסמטיקה' : business.business_type === BUSINESS_TYPES.WELLNESS ? 'רפואה משלימה' : 'ספרות'}</td>
                      <td className="px-3 py-3 text-[#755f64]">{business.business_status === BUSINESS_STATUSES.ACTIVE ? 'פעיל' : 'מושהה'}</td>
                      <td className="px-3 py-3 text-left">
                        <button type="button" disabled={Boolean(changingBusinessId)}
                          onClick={() => void updateBusinessStatus(business)}
                          className="rounded-md border border-[#dfcfc5] px-3 py-1.5 text-xs font-medium text-[#603143] hover:bg-[#f8efea] disabled:opacity-50">
                          {changingBusinessId === business.id ? 'מעדכן...' : business.business_status === BUSINESS_STATUSES.ACTIVE ? 'השהיה' : 'הפעלה'}
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      </div>
    </main>
  );
}