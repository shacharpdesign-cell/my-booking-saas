'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { useRouter } from 'next/navigation';
import type { AuthChangeEvent, Session } from '@supabase/supabase-js';
import { getSupabase } from '../../lib/supabase';

type InviteState = 'loading' | 'ready' | 'invalid';

export default function OwnerInvitePage() {
  const router = useRouter();
  const [inviteState, setInviteState] = useState<InviteState>('loading');
  const [password, setPassword] = useState('');
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    let active = true;
    let unsubscribe = () => {};
    try {
      const supabase = getSupabase();
      void supabase.auth.getSession().then((result: { data: { session: Session | null }; error: unknown }) => {
        if (!active) return;
        setInviteState(!result.error && result.data.session?.user ? 'ready' : 'invalid');
      }).catch(() => {
        if (active) setInviteState('invalid');
      });
      const { data } = supabase.auth.onAuthStateChange((_event: AuthChangeEvent, session: Session | null) => {
        if (active && session?.user) setInviteState('ready');
      });
      unsubscribe = () => data.subscription.unsubscribe();
    } catch {
      void Promise.resolve().then(() => {
        if (active) setInviteState('invalid');
      });
    }

    return () => {
      active = false;
      unsubscribe();
    };
  }, []);

  async function setOwnerPassword(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving || password.length < 12) return;
    setSaving(true);
    setError('');
    try {
      const { error: updateError } = await getSupabase().auth.updateUser({ password });
      if (updateError) throw updateError;
      router.replace('/panel');
    } catch {
      setError('לא ניתן לשמור את הסיסמה. יש לפתוח מחדש את קישור ההזמנה או לפנות לתמיכה.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="relative flex min-h-svh items-center justify-center bg-[#f7f2ee] px-4 py-10 text-[#38252b]">
      <section className="w-full max-w-md rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-6 shadow-[0_12px_34px_rgba(75,38,46,0.07)] sm:p-8">
        <p className="mb-2 text-xs font-semibold text-[#755f64]">MyBooking</p>
        <h1 className="text-xl font-semibold text-[#4c2031]">השלמת הזמנת בעל/ת העסק</h1>
        {inviteState === 'loading' ? (
          <p role="status" className="mt-4 text-sm text-[#806d70]">בודק את קישור ההזמנה...</p>
        ) : inviteState === 'invalid' ? (
          <p role="alert" className="mt-4 text-sm leading-6 text-[#843e47]">קישור ההזמנה אינו תקף או שפג תוקפו. יש לבקש הזמנה חדשה.</p>
        ) : (
          <form onSubmit={setOwnerPassword} className="mt-5 space-y-4">
            <p className="text-sm leading-6 text-[#755f64]">בחרו סיסמה כדי להיכנס לניהול העסק.</p>
            <label htmlFor="invite-password" className="block text-xs font-semibold text-[#5c454b]">סיסמה חדשה</label>
            <input
              id="invite-password"
              type="password"
              autoComplete="new-password"
              minLength={12}
              required
              value={password}
              onChange={event => setPassword(event.target.value)}
              className="auth-input text-left"
              dir="ltr"
            />
            {error && <p role="alert" className="text-sm text-[#843e47]">{error}</p>}
            <button type="submit" disabled={saving || password.length < 12} className="w-full rounded-lg bg-[#552034] px-4 py-3 text-sm font-semibold text-white hover:bg-[#64283e] disabled:cursor-wait disabled:opacity-60">
              {saving ? 'שומר/ת סיסמה...' : 'שמירת סיסמה והמשך'}
            </button>
          </form>
        )}
      </section>
    </main>
  );
}
