'use client';

import { useEffect, useState } from 'react';

type OfferOpportunity = {
  opportunity_type: string;
  opportunity_date: string | null;
  opportunity_start: string | null;
  business_name: string;
  business_slug: string;
};
import Link from 'next/link';

export default function OfferPage() {
  const [token] = useState(() => typeof window === 'undefined' ? '' : window.location.hash.slice(1));
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [opportunity, setOpportunity] = useState<OfferOpportunity | null>(null);
  const [accepting, setAccepting] = useState(false);
  const [accepted, setAccepted] = useState(false);

  useEffect(() => {
    const value = window.location.hash.slice(1);
    if (!/^[0-9a-f]{64}$/i.test(value)) {
      queueMicrotask(() => {
        setError('קישור ההצעה אינו תקין.');
        setLoading(false);
      });
      return;
    }
    void (async () => {
      try {
        const response = await fetch('/api/growth/offers', {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          cache: 'no-store',
          body: JSON.stringify({ action: 'validate', token: value }),
        });
        const result = await response.json();
        if (!response.ok) throw new Error(result.error || 'ההצעה אינה זמינה.');
        setOpportunity(result.opportunity);
      } catch (caught) {
        setError(caught instanceof Error ? caught.message : 'ההצעה אינה זמינה.');
      } finally {
        setLoading(false);
      }
    })();
  }, []);

  async function acceptOffer() {
    setAccepting(true); setError('');
    try {
      const value = window.location.hash.slice(1);
      const response = await fetch('/api/growth/offers', {
        method: 'POST', headers: { 'content-type': 'application/json' }, cache: 'no-store',
        body: JSON.stringify({ action: 'accept', token: value }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.resultCode || result.error || 'ההצעה אינה ניתנת לקבלה כרגע.');
      setAccepted(true);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'ההצעה אינה ניתנת לקבלה כרגע.');
    } finally { setAccepting(false); }
  }

  return (
    <main dir="rtl" className="flex min-h-svh items-center justify-center bg-[#f7f2ee] px-4 py-10 text-[#38252b]">
      <section className="w-full max-w-md rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-6 text-right shadow-[0_18px_46px_rgba(69,32,43,0.10)]">
        {loading ? <p role="status">בודקים את ההצעה...</p> : error ? (
          <><h1 className="text-xl font-semibold text-[#4c2031]">ההצעה אינה זמינה</h1><p role="alert" className="mt-2 text-sm text-[#806d70]">{error}</p></>
        ) : opportunity ? (
          <>
            <p className="text-xs font-semibold text-[#755f64]">הצעה ממועד שהתפנה</p>
            <h1 className="mt-2 text-2xl font-semibold text-[#4c2031]">{opportunity.business_name}</h1>
            <p className="mt-3 text-sm text-[#806d70]">{opportunity.opportunity_type === 'cancelled_slot' ? 'מקום שהתפנה' : 'הזדמנות להזמנה'} · {opportunity.opportunity_date || 'מועד חדש'}{opportunity.opportunity_start ? ` · ${String(opportunity.opportunity_start).slice(0,5)}` : ''}</p>
            <p className="mt-4 text-xs leading-6 text-[#806d70]">פתיחת הקישור אינה קובעת תור. יש לבחור ולאשר את ההזמנה בעמוד העסק.</p>
            {accepted ? <p role="status" className="mt-5 rounded-xl border border-[#d6e3d2] bg-[#f4f8f2] px-4 py-3 text-sm font-semibold text-[#48634b]">ההצעה אושרה וההזמנה נוצרה.</p> : <button type="button" onClick={() => void acceptOffer()} disabled={accepting} className="mt-5 block w-full rounded-xl bg-[#5a2439] px-4 py-3 text-center text-sm font-semibold text-white disabled:opacity-50">{accepting ? 'מאשרים...' : 'אישור ההצעה וההזמנה'}</button>}
            <Link href={`/${encodeURIComponent(opportunity.business_slug)}${token ? `?offer=${token}` : ''}`} className="mt-3 block text-center text-xs text-[#704454] underline underline-offset-4">פתיחת עמוד ההזמנות</Link>
          </>
        ) : null}
      </section>
    </main>
  );
}
