'use client';

import { useEffect, useState } from 'react';
import { getSupabase } from '../../lib/supabase';

function base64ToUint8Array(base64String: string) {
  const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
  const raw = atob(base64);
  return Uint8Array.from([...raw].map((character) => character.charCodeAt(0)));
}

type Device = {
  id: string;
  device_name: string | null;
  status: string;
  last_seen_at: string;
};

export default function PwaPushControls({ profileId }: { profileId: string }) {
  const [permission, setPermission] = useState<NotificationPermission>('default');
  const [devices, setDevices] = useState<Device[]>([]);
  const [configured, setConfigured] = useState(false);
  const [enabled, setEnabled] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');

  useEffect(() => {
    if ('Notification' in window) {
      queueMicrotask(() => setPermission(Notification.permission));
    }
    void (async () => {
      try {
        const keyResponse = await fetch('/api/push/vapid-public-key', { cache: 'no-store' });
        const keyResult = await keyResponse.json();
        if (keyResponse.ok) setConfigured(keyResult.configured === true);

        const { data } = await getSupabase().auth.getSession();
        const accessToken = data.session?.access_token;
        if (accessToken) {
          const response = await fetch('/api/push/subscription', { headers: { Authorization: `Bearer ${accessToken}` }, cache: 'no-store' });
          const result = await response.json();
          if (response.ok) setDevices(result.subscriptions || []);
        }

        const preference = await getSupabase().from('notification_preferences').select('web_push_enabled').eq('profile_id', profileId).maybeSingle();
        if (!preference.error) setEnabled((preference.data as Record<string, unknown>|null)?.web_push_enabled === true);
      } catch {}
    })();
  }, [profileId]);

  async function token() {
    const { data } = await getSupabase().auth.getSession();
    return data.session?.access_token || null;
  }

  async function loadDevices() {
    try {
      const accessToken = await token();
      if (!accessToken) return;
      const response = await fetch('/api/push/subscription', { headers: { Authorization: `Bearer ${accessToken}` }, cache: 'no-store' });
      const result = await response.json();
      if (response.ok) setDevices(result.subscriptions || []);
    } catch {}
  }

  async function enablePush() {
    setBusy(true); setMessage('');
    try {
      if (!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) {
        throw new Error('דפדפן זה אינו תומך ב-Web Push או ב-PWA.');
      }
      const result = await Notification.requestPermission();
      setPermission(result);
      if (result !== 'granted') throw new Error('הרשאת ההתראות נדחתה בדפדפן.');

      const keyResponse = await fetch('/api/push/vapid-public-key', { cache: 'no-store' });
      const keyResult = await keyResponse.json();
      if (!keyResponse.ok || !keyResult.configured || !keyResult.publicKey) {
        throw new Error('VAPID עדיין אינו מופעל בסביבה זו. המכשיר לא נרשם לשליחה חיצונית.');
      }

      const registration = await navigator.serviceWorker.ready;
      let subscription = await registration.pushManager.getSubscription();
      if (!subscription) {
        subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: base64ToUint8Array(keyResult.publicKey).buffer,
        });
      }

      const accessToken = await token();
      if (!accessToken) throw new Error('נדרשת התחברות מחדש.');
      const response = await fetch('/api/push/subscription', {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          subscription: subscription.toJSON(),
          deviceName: /iPhone|iPad|iPod/.test(navigator.userAgent) ? 'iPhone/iPad' : /Android/.test(navigator.userAgent) ? 'Android' : 'Browser',
        }),
      });
      const saveResult = await response.json();
      if (!response.ok) throw new Error(saveResult.error || 'המכשיר לא נשמר.');

      await getSupabase().from('notification_preferences').upsert({
        profile_id: profileId,
        web_push_enabled: true,
        updated_at: new Date().toISOString(),
      }, { onConflict: 'profile_id' });
      setEnabled(true);
      await loadDevices();
      setMessage('המכשיר פעיל. משלוח חיצוני יישאר מושבת עד הפעלה מפורשת של VAPID.');
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'לא ניתן להפעיל Web Push.');
    } finally { setBusy(false); }
  }

  async function disablePush() {
    setBusy(true); setMessage('');
    try {
      const { error } = await getSupabase().from('notification_preferences').upsert({
        profile_id: profileId,
        web_push_enabled: false,
        updated_at: new Date().toISOString(),
      }, { onConflict: 'profile_id' });
      if (error) throw error;
      setEnabled(false);
      setMessage('התראות Web Push כבויות עבור העסק.');
    } catch { setMessage('לא ניתן לעדכן את העדפת ההתראות.'); }
    finally { setBusy(false); }
  }

  async function removeDevice(id: string) {
    setBusy(true); setMessage('');
    try {
      const accessToken = await token();
      if (!accessToken) throw new Error('Authentication required');
      const response = await fetch('/api/push/subscription', {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ id }),
      });
      if (!response.ok) throw new Error('לא ניתן להסיר את המכשיר.');
      await loadDevices();
      setMessage('המכשיר הוסר.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'לא ניתן להסיר את המכשיר.'); }
    finally { setBusy(false); }
  }

  async function testPush() {
    setBusy(true); setMessage('');
    try {
      const accessToken = await token();
      if (!accessToken) throw new Error('Authentication required');
      const response = await fetch('/api/push/test', {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      });
      const result = await response.json();
      setMessage(response.ok ? 'הודעת בדיקה נשלחה.' : (result.message || result.error || 'שליחת הבדיקה מושבתת כרגע.'));
    } catch { setMessage('שליחת הבדיקה נכשלה.'); }
    finally { setBusy(false); }
  }

  return (
    <section className="mt-5 rounded-2xl border border-[#eadbd2] bg-[#faf6f2] p-4" aria-labelledby="web-push-heading">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div><p className="text-[10px] font-bold text-[#987a64]">PWA / Web Push</p><h3 id="web-push-heading" className="mt-1 text-sm font-bold text-[#4c2031]">התראות למכשיר</h3></div>
        <span className="rounded-full bg-[#f1ece9] px-3 py-1 text-[10px] font-bold text-[#806d70]">{configured ? 'VAPID מוגדר' : 'VAPID ממתין'}</span>
      </div>
      <p className="mt-3 text-xs leading-6 text-[#806d70]">ההרשאה והתשלום אינם מבוקשים אוטומטית. ההפעלה מתבצעת רק בלחיצה. ללא VAPID ופעולת הפעלה חיצונית, המערכת נשארת מקומית ומושבתת.</p>
      <div className="mt-4 flex flex-wrap gap-2">
        {enabled ? <button type="button" onClick={()=>void disablePush()} disabled={busy} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 text-xs font-bold text-[#603143]">כיבוי התראות</button> : <button type="button" onClick={()=>void enablePush()} disabled={busy} className="min-h-11 rounded-xl bg-[#315145] px-4 text-xs font-bold text-white">הפעלת התראות במכשיר</button>}
        <button type="button" onClick={()=>void testPush()} disabled={busy || !enabled || devices.length === 0} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 text-xs font-bold text-[#603143] disabled:opacity-50">שליחת הודעת בדיקה</button>
      </div>
      {permission === 'denied' && <p className="mt-3 text-xs text-[#8a4d45]">הרשאת ההתראות חסומה בדפדפן. יש לאפשר אותה בהגדרות האתר.</p>}
      <div className="mt-4 space-y-2">
        {devices.map((device)=><div key={device.id} className="flex items-center justify-between gap-3 rounded-lg border border-[#eadbd2] bg-white p-3"><div><p className="text-xs font-bold text-[#4c2031]">{device.device_name || 'מכשיר דפדפן'}</p><p className="mt-1 text-[10px] text-[#987a64]">פעיל · תצוגה אחרונה {new Date(device.last_seen_at).toLocaleDateString('he-IL')}</p></div><button type="button" onClick={()=>void removeDevice(device.id)} disabled={busy} className="min-h-10 rounded-lg border border-[#d9c8bd] px-3 text-[11px] font-bold text-[#603143]">הסרה</button></div>)}
        {devices.length === 0 && <p className="text-xs text-[#806d70]">אין מכשיר רשום כרגע.</p>}
      </div>
      {message && <p role="status" className="mt-3 text-xs text-[#48634b]">{message}</p>}
    </section>
  );
}
