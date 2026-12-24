'use client';

import { useState, type FormEvent } from 'react';
import { getSupabase } from '../../lib/supabase';

type BusinessInformation = { id: string; business_name: string | null; address: string | null; city: string | null; customer_information: string | null };
const fieldClass = 'w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]';

export default function BusinessInformationForm({ business, onSaved }: {
  business: BusinessInformation;
  onSaved: (values: BusinessInformation) => void;
}) {
  const [businessName, setBusinessName] = useState(business.business_name || '');
  const [address, setAddress] = useState(business.address || '');
  const [city, setCity] = useState(business.city || '');
  const [information, setInformation] = useState(business.customer_information || '');
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<{ error: boolean; text: string } | null>(null);

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving) return;
    setMessage(null);
    const values = { business_name: businessName.trim(), address: address.trim(), city: city.trim(), customer_information: information.replace(/\r\n?/g, '\n').trim() };
    if (!values.business_name || values.business_name.length > 120 || values.address.length > 300 || values.city.length > 100 || values.customer_information.length > 3000) {
      setMessage({ error: true, text: 'הטקסט ארוך מדי. הכתובת מוגבלת ל־300 תווים, העיר ל־100 והמידע ללקוחות ל־3,000.' });
      return;
    }
    setSaving(true);
    try {
      const supabase = getSupabase();
      const { data: { user }, error: authError } = await supabase.auth.getUser();
      if (authError || !user || user.id !== business.id) throw new Error('owner');
      const { data, error } = await supabase.from('profiles').update(values)
        .eq('id', user.id).select('id, business_name, address, city, customer_information').single();
      if (error || !data || data.id !== user.id) throw new Error('save');
      onSaved(data);
      setBusinessName(data.business_name || '');
      setAddress(data.address || '');
      setCity(data.city || '');
      setInformation(data.customer_information || '');
      setMessage({ error: false, text: 'הכתובת, העיר והמידע ללקוחות נשמרו ומוצגים בעמוד ההזמנות.' });
    } catch {
      setMessage({ error: true, text: 'לא ניתן לשמור את פרטי העסק. בדקו שאתם מחוברים לחשבון בעל העסק ונסו שוב. הטקסט שהקלדתם נשמר בטופס.' });
    } finally {
      setSaving(false);
    }
  }

  return <form onSubmit={save} aria-labelledby="business-information-title" aria-busy={saving}
    className="space-y-4 rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.05)] sm:p-7">
    <h3 id="business-information-title" className="text-sm font-semibold text-[#4c2031]">כתובת ומידע ללקוחות</h3>
    <fieldset disabled={saving} className="min-w-0 space-y-4">
      <legend className="sr-only">עריכת פרטים ציבוריים של העסק</legend>
      <div className="grid gap-4 sm:grid-cols-2">
        <label className="block space-y-1.5 sm:col-span-2"><span className="text-xs font-medium text-[#6e595d]">שם העסק</span>
          <input required value={businessName} onChange={e => { setBusinessName(e.target.value); setMessage(null); }} maxLength={120} autoComplete="organization" className={fieldClass} />
        </label>
        <label className="block space-y-1.5"><span className="text-xs font-medium text-[#6e595d]">כתובת העסק</span>
          <input value={address} onChange={e => { setAddress(e.target.value); setMessage(null); }} maxLength={300} autoComplete="street-address" className={fieldClass} />
        </label>
        <label className="block space-y-1.5"><span className="text-xs font-medium text-[#6e595d]">עיר</span>
          <input value={city} onChange={e => { setCity(e.target.value); setMessage(null); }} maxLength={100} autoComplete="address-level2" className={fieldClass} />
        </label>
      </div>
      <label htmlFor="customer-information" className="block text-xs font-medium text-[#6e595d]">מידע ללקוחות</label>
      <p id="customer-information-help" className="text-xs leading-5 text-[#755f64]">מידע שיוצג בעמוד ההזמנות: חניה, הוראות הגעה, הערות ביטול, איחורים או הכנה לתור. טקסט רגיל בלבד. השאירו ריק כדי להסתיר את הסעיף. הערות אלו אינן משנות את כללי ההזמנה או הביטול במערכת.</p>
      <textarea id="customer-information" dir="rtl" rows={7} maxLength={3000} value={information}
        onChange={e => { setInformation(e.target.value); setMessage(null); }}
        aria-describedby="customer-information-help customer-information-count"
        className={`${fieldClass} resize-y whitespace-pre-wrap leading-6`} />
      <p id="customer-information-count" className="text-xs text-[#755f64]">{information.length.toLocaleString('he-IL')} מתוך 3,000 תווים</p>
      <button type="submit" className="rounded-xl bg-[#5a2439] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-60">{saving ? 'שומרים...' : 'שמירת כתובת ומידע ללקוחות'}</button>
    </fieldset>
    <div aria-live="polite" aria-atomic="true">{message && <p role={message.error ? 'alert' : 'status'} className={`rounded-xl border p-3 text-sm ${message.error ? 'border-[#e7c8c3] bg-[#fff5f2] text-[#843e47]' : 'border-[#d9e5d8] bg-[#f5f8f2] text-[#48634b]'}`}>{message.text}</p>}</div>
  </form>;
}
