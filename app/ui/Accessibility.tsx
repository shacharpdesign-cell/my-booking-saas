'use client';

import { useEffect, useRef, useState } from 'react';
import { usePathname } from 'next/navigation';
import Modal from './Modal';
import PolicyLinks from './PolicyLinks';

const KEY = 'lumiera-accessibility-v1';
const defaults = { size: 100, headings: false, links: false, font: false, spacing: false, height: false, weight: false,
  contrast: 'none', saturation: 'none', guide: false, motion: false, cursor: false };
type Preferences = typeof defaults;
type Toggle = 'headings' | 'links' | 'font' | 'spacing' | 'height' | 'weight' | 'guide' | 'motion' | 'cursor';
function readPreferences(value: unknown): Preferences {
  const result = { ...defaults };
  if (!value || typeof value !== 'object') return result;
  const data = value as Record<string, unknown>;
  for (const key of ['headings', 'links', 'font', 'spacing', 'height', 'weight', 'guide', 'motion', 'cursor'] as Toggle[]) result[key] = data[key] === true;
  if (typeof data.size === 'number' && Number.isFinite(data.size)) result.size = Math.min(200, Math.max(100, Math.round(data.size / 10) * 10));
  if (['none', 'dark', 'light', 'high'].includes(String(data.contrast))) result.contrast = String(data.contrast);
  if (['none', 'high', 'low', 'mono'].includes(String(data.saturation))) result.saturation = String(data.saturation);
  return result;
}

export default function Accessibility() {
  const [settings, setSettings] = useState(defaults);
  const [ready, setReady] = useState(false);
  const [open, setOpen] = useState(false);
  const [notice, setNotice] = useState('');
  const guide = useRef<HTMLDivElement>(null);
  const pathname = usePathname();
  useEffect(() => {
    // Preferences are browser-only; load once after hydration to preserve SSR markup.
    // eslint-disable-next-line react-hooks/set-state-in-effect
    try { setSettings(readPreferences(JSON.parse(localStorage.getItem(KEY) || '{}'))); } catch { /* Storage may be unavailable. */ }
    setReady(true);
    const sync = (event: StorageEvent) => {
      if (event.key !== KEY && event.key !== null) return;
      try { setSettings(readPreferences(JSON.parse(event.newValue || '{}'))); } catch { setSettings({ ...defaults }); }
    };
    window.addEventListener('storage', sync);
    return () => window.removeEventListener('storage', sync);
  }, []);
  useEffect(() => {
    if (!ready) return;
    const root = document.documentElement;
    root.style.fontSize = `${settings.size}%`;
    for (const [key, value] of Object.entries(settings)) root.setAttribute(`data-a11y-${key}`, String(value));
    try { localStorage.setItem(KEY, JSON.stringify(settings)); } catch { /* Controls work without persistence. */ }
  }, [settings, ready]);
  useEffect(() => {
    if (!settings.guide) return;
    const move = (y: number) => { if (guide.current) guide.current.style.top = `${Math.max(0, Math.min(innerHeight - 4, y))}px`; };
    const pointer = (event: PointerEvent) => move(event.clientY);
    const focus = (event: FocusEvent) => {
      if (event.target instanceof HTMLElement) move(event.target.getBoundingClientRect().bottom + 4);
    };
    window.addEventListener('pointermove', pointer);
    window.addEventListener('focusin', focus);
    return () => { window.removeEventListener('pointermove', pointer); window.removeEventListener('focusin', focus); };
  }, [settings.guide]);
  const toggle = (key: Toggle, label: string) => <button type="button" aria-pressed={settings[key]}
    onClick={() => setSettings(current => ({ ...current, [key]: !current[key] }))}>
    <span aria-hidden="true">{settings[key] ? '✓ ' : ''}</span>{label}
  </button>;
  return <>
    <button type="button" className={`a11y-launcher${pathname === '/panel' ? ' a11y-launcher-panel' : ''}`}
      aria-label="פתיחת כלי נגישות" aria-haspopup="dialog" aria-expanded={open} aria-controls={open ? 'accessibility-controls' : undefined}
      onClick={() => setOpen(true)}>
      <svg viewBox="0 0 32 32" width="30" height="30" fill="none" stroke="currentColor" strokeWidth="2.3" aria-hidden="true">
        <circle cx="16" cy="6" r="3" fill="currentColor" stroke="none" /><path d="M5 12l11 2 11-2M16 14v7m0-1-7 9m7-9 7 9" strokeLinecap="round" />
      </svg>
    </button>
    {settings.guide && <div ref={guide} className="a11y-reading-guide" aria-hidden="true" />}
    {open && <Modal label="כלי נגישות" onClose={() => setOpen(false)} className="a11y-drawer">
      <div id="accessibility-controls">
        <header className="a11y-drawer-header"><h2>כלי נגישות</h2><button type="button" onClick={() => setOpen(false)} aria-label="סגירת כלי נגישות">✕</button></header>
        <p>התאימו את התצוגה לצרכים שלכם. ההעדפות נשמרות במכשיר זה.</p>
        <fieldset><legend>תוכן וטקסט</legend>
          <div className="a11y-size"><button type="button" aria-label="הקטנת גודל הטקסט" disabled={settings.size <= 100} onClick={() => setSettings(s => ({ ...s, size: s.size - 10 }))}>א−</button>
            <output aria-live="polite" aria-label="גודל הטקסט">{settings.size}%</output>
            <button type="button" aria-label="הגדלת גודל הטקסט" disabled={settings.size >= 200} onClick={() => setSettings(s => ({ ...s, size: s.size + 10 }))}>א+</button></div>
          <div className="a11y-grid">{toggle('headings', 'הדגשת כותרות')}{toggle('links', 'הדגשת קישורים')}{toggle('font', 'גופן ידידותי לדיסלקציה')}{toggle('spacing', 'ריווח בין אותיות')}{toggle('height', 'גובה שורות מוגדל')}{toggle('weight', 'טקסט מודגש')}</div>
          <p className="a11y-hint">הגופן החלופי משתמש ב־Arial בעברית ובגופן מרווח באותיות לטיניות; העדפת הקריאה אישית.</p>
        </fieldset>
        <fieldset><legend>צבע וניגודיות</legend><div className="a11y-grid">
          {([['dark', 'ניגודיות כהה'], ['light', 'ניגודיות בהירה'], ['high', 'ניגודיות גבוהה']] as const).map(([value, label]) =>
            <button type="button" key={value} aria-label={label} aria-pressed={settings.contrast === value} onClick={() => setSettings(s => ({ ...s, contrast: s.contrast === value ? 'none' : value }))}><span aria-hidden="true">{settings.contrast === value && '✓ '}</span>{label}</button>)}
          {([['high', 'רוויה גבוהה'], ['low', 'רוויה נמוכה'], ['mono', 'גווני אפור']] as const).map(([value, label]) =>
            <button type="button" key={value} aria-label={label} aria-pressed={settings.saturation === value} onClick={() => setSettings(s => ({ ...s, saturation: s.saturation === value ? 'none' : value }))}><span aria-hidden="true">{settings.saturation === value && '✓ '}</span>{label}</button>)}
        </div></fieldset>
        <fieldset><legend>כלי עזר</legend><div className="a11y-grid">{toggle('guide', 'סרגל קריאה')}{toggle('motion', 'עצירת אנימציות')}{toggle('cursor', 'סמן עכבר מוגדל')}</div></fieldset>
        <button type="button" className="a11y-reset" onClick={() => { setSettings({ ...defaults }); setNotice('כל הגדרות הנגישות אופסו.'); }}>איפוס כל ההגדרות</button>
        <p role="status">{notice}</p>
        <PolicyLinks onNavigate={() => setOpen(false)} />
      </div>
    </Modal>}
  </>;
}
