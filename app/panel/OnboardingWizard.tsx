'use client';
import React, { useEffect, useState } from 'react';
import { getSupabase } from '../../lib/supabase';

const STEPS = [
  ['business_type_done','סוג העסק','business'],
  ['business_info_done','פרטי העסק','business'],
  ['appearance_done','תבנית עיצוב','appearance'],
  ['branding_done','לוגו, כיסוי וגלריה','appearance'],
  ['services_done','שירותים ומחירים','services'],
  ['hours_done','שעות והעדפות הזמנה','settings'],
  ['preview_done','תצוגה מקדימה','appearance'],
  ['sharing_done','שיתוף קישור','business'],
] as const;

export default function OnboardingWizard({ saveProgress, onNavigate }: { saveProgress:(progress: Record<string, boolean>) => Promise<void>; onNavigate:(view:string)=>void }) {
  const [progress, setProgress] = useState<Record<string, boolean>>({});
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState('');
  const completed = STEPS.filter(([key]) => progress[key]).length;

  useEffect(() => {
    let active = true;
    void (async () => {
      try {
        const supabase = getSupabase();
        const { data: { user } } = await supabase.auth.getUser();
        if (!active || !user) return;
        const [profileResult, servicesResult, policyResult, appearanceResult, progressResult] = await Promise.all([
          supabase.from('profiles').select('id,business_name,business_type,address,weekly_hours,business_status,logo_url,cover_url').eq('id', user.id).maybeSingle(),
          supabase.from('services').select('id,is_active,duration_minutes').eq('profile_id', user.id).eq('is_active', true),
          supabase.from('booking_policies').select('profile_id').eq('profile_id', user.id).maybeSingle(),
          supabase.from('appearance_settings').select('profile_id').eq('profile_id', user.id).maybeSingle(),
          supabase.from('onboarding_progress').select('*').eq('profile_id', user.id).maybeSingle(),
        ]);
        if (!active) return;
        const profile = profileResult.data;
        const persisted = progressResult.data;
        setProgress({
          business_type_done: Boolean(profile?.business_type),
          business_info_done: Boolean(profile?.business_name?.trim() && profile?.address?.trim()),
          services_done: Boolean(servicesResult.data?.some((service: { is_active: boolean | null; duration_minutes: number | null }) => service.is_active && Number(service.duration_minutes) > 0)),
          hours_done: Boolean(profile?.weekly_hours && typeof profile.weekly_hours === 'object'),
          cancellation_done: Boolean(policyResult.data),
          appearance_done: Boolean(appearanceResult.data),
          branding_done: Boolean(appearanceResult.data && (profile?.logo_url || profile?.cover_url)),
          preview_done: Boolean(appearanceResult.data?.published_at),
          sharing_done: Boolean(profile?.business_status === 'active'),
          ...Object.fromEntries(Object.entries(persisted || {}).filter(([key]) => STEPS.some(([stepKey]) => stepKey === key)).map(([key, value]) => [key, Boolean(value)])),
        });
      } catch {
        if (active) setMessage('לא ניתן לטעון את מצב ההקמה מהגדרות העסק.');
      }
    })();
    return () => { active = false; };
  }, []);

  async function save() {
    setSaving(true); setMessage('');
    try {
      await saveProgress(progress);
      setMessage('התקדמות ההקמה נשמרה.');
    } catch { setMessage('לא ניתן לשמור את ההתקדמות כרגע.'); }
    finally { setSaving(false); }
  }

  return (
    <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5" dir="rtl">
      <div className="flex items-end justify-between gap-3"><div><p className="text-xs font-semibold text-[#9a8076]">הקמת העסק</p><h2 className="mt-1 text-lg font-bold text-[#4c2031]">התקדמות</h2></div><span className="text-xs font-bold text-[#765840]">{completed}/{STEPS.length}</span></div>
      <div className="mt-4 h-2 overflow-hidden rounded-full bg-[#eee4da]"><div className="h-full rounded-full bg-[#765840] transition-all" style={{ width:`${(completed/STEPS.length)*100}%` }} /></div>
      <div className="mt-4 grid gap-2 sm:grid-cols-2">
        {STEPS.map(([key,label,target]) => (
          <button key={key} type="button" onClick={() => onNavigate(target)} className="flex min-h-11 items-center justify-between gap-3 rounded-xl border border-[#eadbd2] px-3 py-2 text-sm text-right"><span className="flex items-center gap-3"><span className={`size-4 shrink-0 rounded-sm border ${progress[key] ? 'border-[#5d754f] bg-[#5d754f]' : 'border-[#bda99e] bg-white'}`} aria-hidden="true" />{label}</span><span className="text-xs font-bold text-[#765840]">{progress[key] ? 'הושלם' : 'להשלמה'} ←</span></button>
        ))}
      </div>
      <button type="button" disabled={saving} onClick={() => void save()} className="mt-4 min-h-11 w-full rounded-xl bg-[#5a2439] px-4 py-2 text-xs font-bold text-white disabled:opacity-50">{saving ? 'שומר...' : 'שמירת התקדמות'}</button>
      {message && <p role="status" className="mt-3 text-xs">{message}</p>}
    </section>
  );
}
