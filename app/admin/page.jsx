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
                <option value={BUSINESS_TYPES.TRAINER}>אימונים אישיים</option>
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
                      <td className="px-3 py-3 text-[#755f64]">{business.business_type === BUSINESS_TYPES.TRAINER ? 'מאמנים' : 'ברברים'}</td>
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