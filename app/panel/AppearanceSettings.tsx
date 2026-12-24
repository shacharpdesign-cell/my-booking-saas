'use client';
import React, { useEffect, useState } from 'react';
import { getSupabase } from '../../lib/supabase';
import { getBrandTemplates } from '../../lib/brandTemplates.mjs';

export default function AppearanceSettings({ businessType, businessName, saveAppearance }: { businessType:string; businessName?:string; saveAppearance:(values: Record<string, unknown>) => Promise<void> }) {
  const compatible = getBrandTemplates(businessType);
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
  const [instagramUrl, setInstagramUrl] = useState('');
  const [facebookUrl, setFacebookUrl] = useState('');
  const [storageUsage, setStorageUsage] = useState(0);
  const [storageRemaining, setStorageRemaining] = useState(2500000);
  const [assets, setAssets] = useState<Array<{id:string;kind:string;public_url:string;byte_size:number}>>([]);
  const [uploading, setUploading] = useState(false);

  useEffect(() => {
    let active = true;
    void (async () => {
      const supabase = getSupabase();
      const { data: { user } } = await supabase.auth.getUser();
      if (!active || !user) return;
      const [appearanceResult, profileResult] = await Promise.all([
        supabase.from('appearance_settings').select('*').eq('profile_id', user.id).maybeSingle(),
        supabase.from('profiles').select('accent_color,business_description,logo_url,cover_url,google_review_url,instagram_url,facebook_url').eq('id', user.id).maybeSingle(),
      ]);
      if (!active) return;
      const appearance = appearanceResult.data;
      const profile = profileResult.data;
      const templateId = appearance?.template_id || appearance?.draft_template_id || compatible[0]?.id || 'terra';
      setDraftTemplate(templateId);
      setPublishedTemplate(appearance?.template_id || null);
      setAccent(appearance?.accent_color || profile?.accent_color || compatible[0]?.colors.accent || '#765840');
      setLogoUrl(appearance?.logo_url || profile?.logo_url || '');
      setCoverUrl(appearance?.cover_url || profile?.cover_url || '');
      setGalleryUrls((Array.isArray(appearance?.gallery) ? appearance.gallery : []).join('\n'));
      setGoogleReviewUrl(profile?.google_review_url || '');
      setDescription(appearance?.description || profile?.business_description || '');
      setInstagramUrl(profile?.instagram_url || '');
      setFacebookUrl(profile?.facebook_url || '');
      const session = await supabase.auth.getSession();
      const token = session.data.session?.access_token;
      if (token) {
        const usage = await fetch('/api/branding-images', { headers: { Authorization: `Bearer ${token}` }, cache: 'no-store' }).then(result => result.json()).catch(() => null);
        if (usage?.assets) { setAssets(usage.assets); setStorageUsage(usage.totalBytes || 0); setStorageRemaining(usage.remainingBytes || 0); }
      }
    })();
    return () => { active = false; };
  }, [businessType, compatible[0]?.id]);

  function validImageUrl(value: string) {
    if (!value) return true;
    try { const url = new URL(value); return url.protocol === 'https:' && ['http:', 'https:'].includes(url.protocol); } catch { return false; }
  }

  async function refreshAssets() {
    const supabase = getSupabase();
    const session = await supabase.auth.getSession();
    const token = session.data.session?.access_token;
    if (!token) return;
    const usage = await fetch('/api/branding-images', { headers: { Authorization: `Bearer ${token}` }, cache: 'no-store' }).then(result => result.json()).catch(() => null);
    if (usage?.assets) { setAssets(usage.assets); setStorageUsage(usage.totalBytes || 0); setStorageRemaining(usage.remainingBytes || 0); }
  }

  async function compressImage(file: File, kind: 'logo'|'cover'|'gallery') {
    const bitmap = await createImageBitmap(file);
    const maxWidth = kind === 'logo' ? 512 : kind === 'cover' ? 1600 : 1200;
    const scale = Math.min(1, maxWidth / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const context = canvas.getContext('2d');
    if (!context) throw new Error('compression');
    context.fillStyle = '#ffffff'; context.fillRect(0, 0, canvas.width, canvas.height); context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise<Blob>((resolve, reject) => canvas.toBlob(value => value ? resolve(value) : reject(new Error('compression')), 'image/webp', kind === 'logo' ? 0.78 : 0.82));
    bitmap.close();
    return new File([blob], `${kind}.webp`, { type: 'image/webp' });
  }

  async function uploadImage(file: File, kind: 'logo'|'cover'|'gallery', replaceId = '') {
    setUploading(true); setMessage('');
    try {
      if (!['image/jpeg','image/png','image/webp','image/heic','image/heif'].includes(file.type) && !file.name.toLowerCase().match(/\.(jpg|jpeg|png|webp|heic|heif)$/)) throw new Error('type');
      const compressed = await compressImage(file, kind);
      const supabase = getSupabase();
      const session = await supabase.auth.getSession();
      const token = session.data.session?.access_token;
      if (!token) throw new Error('auth');
      const form = new FormData(); form.set('kind', kind); form.set('replaceId', replaceId); form.set('file', compressed);
      const response = await fetch('/api/branding-images', { method:'POST', headers:{ Authorization:`Bearer ${token}` }, body:form });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'upload');
      if (kind === 'logo') setLogoUrl(result.publicUrl);
      if (kind === 'cover') setCoverUrl(result.publicUrl);
      if (kind === 'gallery') setGalleryUrls(current => `${current}${current ? '\n' : ''}${result.publicUrl}`);
      await refreshAssets();
      setMessage('התמונה נשמרה ותמונת ה־WebP מעודכנת.');
    } catch (error) {
      setMessage(error instanceof Error && error.message !== 'upload' ? 'לא ניתן לעבד את קובץ התמונה.' : 'לא ניתן להעלות את התמונה כרגע.');
    } finally { setUploading(false); }
  }

  async function deleteImage(assetId: string) {
    setUploading(true); setMessage('');
    try {
      const supabase = getSupabase(); const session = await supabase.auth.getSession(); const token = session.data.session?.access_token;
      if (!token) throw new Error('auth');
      const response = await fetch('/api/branding-images', { method:'DELETE', headers:{ Authorization:`Bearer ${token}`,'content-type':'application/json' }, body:JSON.stringify({ assetId }) });
      const result = await response.json(); if (!response.ok) throw new Error(result.error);
      await refreshAssets(); setMessage('התמונה נמחקה.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'לא ניתן למחוק את התמונה.'); } finally { setUploading(false); }
  }

  async function save(published: boolean) {
    function validSocial(value: string, domains: string[]) {
      if (!value.trim()) return true;
      try { const url = new URL(value); return url.protocol === 'https:' && domains.includes(url.hostname.toLowerCase().replace(/^www\./,'')); } catch { return false; }
    }
    if (!validSocial(instagramUrl,['instagram.com']) || !validSocial(facebookUrl,['facebook.com','fb.com'])) {
      setMessage('יש להזין כתובת Instagram או Facebook HTTPS מתחום נתמך.');
      return;
    }
    if (!validImageUrl(logoUrl) || !validImageUrl(coverUrl)) {
      setMessage('קישור הלוגו או תמונת הכיסוי חייב להתחיל ב־https://.');
      return;
    }
    setSaving(true); setMessage('');
    try {
      await saveAppearance({ draftTemplateId:draftTemplate, templateId:published ? draftTemplate : undefined, accentColor:accent, logoUrl, coverUrl, galleryUrls:galleryUrls.split('\n').map(url=>url.trim()).filter(Boolean), googleReviewUrl, instagramUrl, facebookUrl, description, published });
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
      <div className="mt-4 grid grid-cols-1 gap-3 sm:grid-cols-3">
        {compatible.map((template) => (
          <button key={template.id} type="button" aria-pressed={draftTemplate === template.id} onClick={() => { setDraftTemplate(template.id); setAccent(template.colors.accent); }} className={`overflow-hidden rounded-xl border text-right ${draftTemplate === template.id ? 'border-[#5a2439] ring-2 ring-[#5a2439]/15' : 'border-[#eadbd2]'}`}>
            <div className="h-24 p-2" style={{background:template.colors.background}}>
              <div className="h-full rounded-lg p-3 shadow-sm" style={{background:template.colors.surface,color:template.colors.ink,borderRadius:template.layout==='soft'?'18px':template.layout==='organic'?'12px':'4px'}}>
                <span className="block text-[10px] font-bold">{businessName || 'שם העסק'}</span>
                <span className="mt-2 block h-2 w-16 rounded-full opacity-70" style={{background:template.colors.accent}} />
                <span className="mt-2 block h-8 rounded-md border opacity-60" style={{borderColor:template.colors.muted}} />
              </div>
            </div>
            <div className="p-3"><strong className="block text-sm">{template.name}</strong><span className="mt-1 block text-xs leading-5 text-[#806d70]">{template.description}</span></div>
          </button>
        ))}
      </div>
      <div className="mt-5 grid gap-3 sm:grid-cols-2">
        <label className="grid gap-1 text-xs font-semibold">צבע מותג<input type="color" value={accent} onChange={(event) => setAccent(event.target.value)} className="min-h-11 rounded-xl border bg-white p-1" /></label>
        <label className="grid gap-1 text-xs font-semibold sm:col-span-2">תיאור העסק<textarea value={description} onChange={(event) => setDescription(event.target.value)} maxLength={1000} rows={4} className="rounded-xl border px-3 py-2" /></label>
        <div className="sm:col-span-2 grid gap-3 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4">
          <div className="flex flex-wrap items-center justify-between gap-2"><p className="text-xs font-semibold">תמונות המותג</p><p className="text-xs text-[#806d70]">{(storageUsage/1024).toFixed(0)} KB בשימוש · {(storageRemaining/1024).toFixed(0)} KB נותרו · {assets.length}/8</p></div>
          {(['logo','cover','gallery'] as const).map(kind => {
            const kindAssets = assets.filter(asset => asset.kind === kind);
            return <div key={kind} className="rounded-lg border border-[#eadbd2] bg-white p-3">
              <p className="text-xs font-semibold">{kind==='logo'?'לוגו':kind==='cover'?'תמונת כיסוי':'גלריה'}</p>
              <input type="file" accept="image/jpeg,image/png,image/webp,image/heic,image/heif" capture={kind==='gallery'?'environment':undefined} disabled={uploading || (kind==='gallery' && assets.length>=8)} onChange={event=>{const file=event.target.files?.[0];if(file)void uploadImage(file,kind,kindAssets[0]?.id||'');event.currentTarget.value='';}} className="mt-2 block w-full text-xs" />
              {kindAssets.length>0 && <div className="mt-3 grid grid-cols-3 gap-2 sm:grid-cols-6">{kindAssets.map(asset=><div key={asset.id} className="relative aspect-square overflow-hidden rounded-lg border"><img src={asset.public_url} alt="" className="h-full w-full object-cover"/><button type="button" disabled={uploading} onClick={()=>void deleteImage(asset.id)} className="absolute left-1 top-1 rounded-full bg-white px-2 py-1 text-[10px] font-bold text-[#843e47]">מחיקה</button></div>)}</div>}
            </div>;
          })}
        </div>
        <label className="grid gap-1 text-xs font-semibold sm:col-span-2">כתובת ביקורת Google<input type="url" value={googleReviewUrl} onChange={(event)=>setGoogleReviewUrl(event.target.value)} placeholder="https://g.page/..." className="min-h-11 rounded-xl border px-3" /></label>
        <label className="grid gap-1 text-xs font-semibold">Instagram<input type="url" value={instagramUrl} onChange={(event)=>setInstagramUrl(event.target.value)} placeholder="https://instagram.com/…" className="min-h-11 rounded-xl border px-3" /></label>
        <label className="grid gap-1 text-xs font-semibold">Facebook<input type="url" value={facebookUrl} onChange={(event)=>setFacebookUrl(event.target.value)} placeholder="https://facebook.com/…" className="min-h-11 rounded-xl border px-3" /></label>
      </div>
      <div className="mt-4 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4"><p className="text-xs font-semibold">תצוגה מקדימה</p><div className="mt-3 rounded-lg border-l-4 bg-white p-3" style={{ borderLeftColor:accent }}><strong className="block text-sm">{compatible.find((template) => template.id === draftTemplate)?.name}</strong><span className="mt-1 block text-xs text-[#806d70]">{description || 'תיאור העסק יופיע בעמוד ההזמנות.'}</span>{publishedTemplate === draftTemplate && <span className="mt-2 inline-block rounded-full bg-[#edf2e9] px-2 py-1 text-[10px] font-bold text-[#59704c]">פורסם</span>}</div></div>
      <div className="mt-4 flex flex-wrap gap-2"><button type="button" disabled={saving} onClick={() => void save(false)} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-2 text-xs font-bold">שמירת טיוטה</button><button type="button" disabled={saving} onClick={() => void save(true)} className="min-h-11 rounded-xl bg-[#5a2439] px-4 py-2 text-xs font-bold text-white">פרסום תבנית</button><button type="button" disabled={saving} onClick={() => { setDraftTemplate(compatible[0]?.id || 'barber'); setAccent('#765840'); setLogoUrl(''); setCoverUrl(''); setGalleryUrls(''); setGoogleReviewUrl(''); setDescription(''); setPublishedTemplate(null); }} className="min-h-11 rounded-xl px-4 py-2 text-xs font-bold underline underline-offset-4">שחזור ברירת מחדל</button></div>
      {message && <p role="status" className="mt-3 text-xs">{message}</p>}
    </section>
  );
}
