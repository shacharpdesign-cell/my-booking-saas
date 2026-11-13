'use client';

import { useEffect, useState } from 'react';

export default function TrainerRegistrationManagement() {
  const [token, setToken] = useState('');
  const [reason, setReason] = useState('');
  const [notice, setNotice] = useState('');
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const [cancelled, setCancelled] = useState(false);

  useEffect(() => {
    function readToken() {
      const value = window.location.hash.slice(1);
      setToken(/^[0-9a-f]{64}$/.test(value) ? value : '');
    }
    readToken();
    window.addEventListener('hashchange', readToken);
    return () => window.removeEventListener('hashchange', readToken);
  }, []);

  async function cancelRegistration(event) {
    event.preventDefault();
    if (!token || saving || cancelled) return;
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const response = await fetch('/api/trainer/registration-management', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({ token, reason: reason.trim() }),
      });
      const result = await response.json();
      if (!response.ok || result.resultCode !== 'CANCELLED') {
        throw new Error(result.error || 'לא ניתן לבטל את ההרשמה.');
      }
      setCancelled(true);
      setNotice('ההרשמה בוטלה והמקום התפנה.');
      window.history.replaceState(null, '', window.location.pathname);
      setToken('');
    } catch (requestError) {
      setError(requestError instanceof Error ? requestError.message : 'לא ניתן לבטל את ההרשמה כרגע.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="min-h-svh bg-[#f5f3ed] px-4 py-10 text-[#283632]">
      <section className="mx-auto max-w-xl rounded-lg border border-[#d9e0d7] bg-white p-5 sm:p-7">
        <p className="text-xs font-semibold text-[#587067]">ניהול הרשמה</p>
        <h1 className="mt-1 text-2xl font-semibold text-[#243932]">ביטול הרשמה לאימון</h1>
        <p className="mt-3 text-sm leading-6 text-[#64756e]">הקישור אישי וחד־פעמי. לאחר הביטול אי אפשר להשתמש בו שוב.</p>
        {notice && <p role="status" className="mt-5 rounded-md border border-[#bfd0c2] bg-[#f2f7f0] p-3 text-sm text-[#315145]">{notice}</p>}
        {error && <p role="alert" className="mt-5 rounded-md border border-[#dfc0b9] bg-[#fff4f0] p-3 text-sm text-[#7b3540]">{error}</p>}
        {!notice && token && <form onSubmit={cancelRegistration} className="mt-5 space-y-4">
          <label className="block text-sm font-medium">סיבה לביטול (לא חובה)
            <textarea maxLength={500} rows={3} value={reason} onChange={event => setReason(event.target.value)} className="mt-1 w-full rounded-lg border border-[#d8c8bd] bg-white px-3 py-2 text-sm outline-none focus:border-[#7b3b51] focus:ring-2 focus:ring-[#ead8dd]" />
          </label>
          <button type="submit" disabled={saving} className="rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{saving ? 'מבטל...' : 'אישור ביטול'}</button>
        </form>}
        {!notice && !token && <p role="status" className="mt-5 rounded-md bg-[#f3f6f1] p-3 text-sm text-[#65756c]">קישור הביטול חסר או אינו תקין.</p>}
      </section>
    </main>
  );
}