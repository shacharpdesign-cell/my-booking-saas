'use client';
import React, { useState } from 'react';

const TEMPLATES = [
  { id:'barber', name:'Atelier Hair', industry:'barber', description:'עריכה אלגנטית ובעלת נוכחות.' },
  { id:'beauty', name:'Pearl Beauty', industry:'beauty', description:'מרחב קוסמטי רך ומעודן.' },
  { id:'fit', name:'Forma Training', industry:'fit', description:'תצוגת אימון אנרגטית ומוביילית.' },
];

export default function AppearanceSettings({ businessType, saveAppearance }: { businessType:string; saveAppearance:(values: Record<string, unknown>) => Promise<void> }) {
  const compatible = TEMPLATES.filter((template) => template.industry === businessType);
  const [draftTemplate, setDraftTemplate] = useState(compatible[0]?.id || 'barber');
  const [accent, setAccent] = useState('#765840');
  const [logoUrl, setLogoUrl] = useState('');
  const [coverUrl, setCoverUrl] = useState('');
  const [galleryUrls, setGalleryUrls] = useState('');
  const [googleReviewUrl, setGoogleReviewUrl] = useState('');
  const [description, setDescription] = useState('');
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState('');
  const [publishedTemplate, setPublishedTemplate] = useState<string | null>(null);

  function validImageUrl(value: string) {
    if (!value) return true;
    try { const url = new URL(value); return url.protocol === 'https:' && ['http:', 'https:'].includes(url.protocol); } catch { return false; }
  }

  async function save(published: boolean) {
    if (!validImageUrl(logoUrl) || !validImageUrl(coverUrl)) {
      setMessage('קישור הלוגו או תמונת הכיסוי חייב להתחיל ב־https://.');
      return;
    }
    setSaving(true); setMessage('');
    try {
      await saveAppearance({ draftTemplateId:draftTemplate, templateId:published ? draftTemplate : undefined, accentColor:accent, logoUrl, coverUrl, galleryUrls:galleryUrls.split('\n').map(url=>url.trim()).filter(Boolean), googleReviewUrl, description, published });
      if (published) setPublishedTemplate(draftTemplate);
      setMessage(published ? 'התבנית פורסמה.' : 'טיוטת התבנית נשמרה.');
    } catch {
      setMessage('לא ניתן לשמור את מראה העסק כרגע.');
    } finally { setSaving(false); }
  }

  return (
    <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5 text-right" dir="rtl">
      <p className="text-xs font-semibold text-[#9a8076]">מותג עמוד ההזמנות</p>
      <h2 className="mt-1 text-lg font-bold text-[#4c2031]">עיצוב ומידע עסקי</h2>
      <div className="mt-4 grid gap-3 sm:grid-cols-2">
        {compatible.map((template) => (
          <button key={template.id} type="button" aria-pressed={draftTemplate === template.id} onClick={() => setDraftTemplate(template.id)} className={`min-h-24 rounded-xl border p-4 text-right ${draftTemplate === template.id ? 'border-[#5a2439] bg-[#f7eee8]' : 'border-[#eadbd2] bg-white'}`}>
            <strong className="block text-sm">{template.name}</strong><span className="mt-1 block text-xs text-[#806d70]">{template.description}</span>
          </button>
        ))}
      </div>
      <div className="mt-5 grid gap-3 sm:grid-cols-2">
        <label className="grid gap-1 text-xs font-semibold">צבע מותג<input type="color" value={accent} onChange={(event) => setAccent(event.target.value)} className="min-h-11 rounded-xl border bg-white p-1" /></label>
        <label className="grid gap-1 text-xs font-semibold">קישור לוגו<input type="url" value={logoUrl} onChange={(event) => setLogoUrl(event.target.value)} placeholder="https://" className="min-h-11 rounded-xl border px-3" /></label>
        <label className="grid gap-1 text-xs font-semibold sm:col-span-2">תיאור העסק<textarea value={description} onChange={(event) => setDescription(event.target.value)} maxLength={1000} rows={4} className="rounded-xl border px-3 py-2" /></label>
        <label className="grid gap-1 text-xs font-semibold sm:col-span-2">קישור תמונת כיסוי<input type="url" value={coverUrl} onChange={(event) => setCoverUrl(event.target.value)} placeholder="https://" className="min-h-11 rounded-xl border px-3" /></label>
        <label className="grid gap-1 text-xs font-semibold sm:col-span-2">גלריית תמונות - כתובת בכל שורה<textarea value={galleryUrls} onChange={(event)=>setGalleryUrls(event.target.value)} rows={3} placeholder={'https://...\nhttps://...'} className="rounded-xl border px-3 py-2" /></label>
        <label className="grid gap-1 text-xs font-semibold sm:col-span-2">כתובת ביקורת Google<input type="url" value={googleReviewUrl} onChange={(event)=>setGoogleReviewUrl(event.target.value)} placeholder="https://g.page/..." className="min-h-11 rounded-xl border px-3" /></label>
      </div>
      <div className="mt-4 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4"><p className="text-xs font-semibold">תצוגה מקדימה</p><div className="mt-3 rounded-lg border-l-4 bg-white p-3" style={{ borderLeftColor:accent }}><strong className="block text-sm">{compatible.find((template) => template.id === draftTemplate)?.name}</strong><span className="mt-1 block text-xs text-[#806d70]">{description || 'תיאור העסק יופיע בעמוד ההזמנות.'}</span>{publishedTemplate === draftTemplate && <span className="mt-2 inline-block rounded-full bg-[#edf2e9] px-2 py-1 text-[10px] font-bold text-[#59704c]">פורסם</span>}</div></div>
      <div className="mt-4 flex flex-wrap gap-2"><button type="button" disabled={saving} onClick={() => void save(false)} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-2 text-xs font-bold">שמירת טיוטה</button><button type="button" disabled={saving} onClick={() => void save(true)} className="min-h-11 rounded-xl bg-[#5a2439] px-4 py-2 text-xs font-bold text-white">פרסום תבנית</button><button type="button" disabled={saving} onClick={() => { setDraftTemplate(compatible[0]?.id || 'barber'); setAccent('#765840'); setLogoUrl(''); setCoverUrl(''); setGalleryUrls(''); setGoogleReviewUrl(''); setDescription(''); setPublishedTemplate(null); }} className="min-h-11 rounded-xl px-4 py-2 text-xs font-bold underline underline-offset-4">שחזור ברירת מחדל</button></div>
      {message && <p role="status" className="mt-3 text-xs">{message}</p>}
    </section>
  );
}
