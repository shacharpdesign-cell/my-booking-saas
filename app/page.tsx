'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { useRouter } from 'next/navigation';
import type { AuthChangeEvent, Session, User } from '@supabase/supabase-js';
import { getSupabase } from '../lib/supabase';
import BusinessOnboardingWizard, { type WizardDraft } from './ui/BusinessOnboardingWizard';
import { sanitizeOnboardingDraft } from '../lib/onboardingDraft.mjs';
import { isBusinessType } from '../lib/businessModules.mjs';

type AuthMode = 'login' | 'signup' | 'forgot' | 'recovery';
type Message = { type: 'success' | 'error'; text: string } | null;

const pendingSignupRequests = new Map<string, Promise<{ alreadyCompleted: boolean; profileId?: string }>>();

async function completePendingSignup(user: User, accessTokenOverride?: string) {
  const pending = user.user_metadata?.booking_signup;
  if (!pending) return { alreadyCompleted: true };
  const accessToken = accessTokenOverride;
  if (!accessToken) {
    const supabase = getSupabase();
    const { data: sessionData } = await supabase.auth.getSession();
    const sessionToken = sessionData.session?.access_token;
    if (!sessionToken) throw new Error('ההתחברות אינה פעילה. יש להתחבר שוב.');
    return completePendingSignup(user, sessionToken);
  }

  const name = typeof pending.business_name === 'string' ? pending.business_name.trim() : '';
  const slug = typeof pending.slug === 'string' ? pending.slug : '';
  const type = pending.business_type;
  if (!name || name.length > 120 || slug.length > 63
      || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || !isBusinessType(type)) {
    throw new Error('פרטי פתיחת העסק אינם תקינים. יש לפנות לתמיכה.');
  }

  const existingRequest = pendingSignupRequests.get(accessToken);
  if (existingRequest) return existingRequest;

  const request = (async () => {
    const response = await fetch('/api/auth/complete-signup', {
      method: 'POST',
      headers: { 'content-type': 'application/json', Authorization: `Bearer ${accessToken}` },
      cache: 'no-store',
      body: JSON.stringify({ bookingSignup: { business_name: name, slug, business_type: type }, onboarding_draft: sanitizeOnboardingDraft(pending.onboarding_draft) }),
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error || 'החשבון נוצר אך פתיחת העסק לא הושלמה.');
    if (result.completed !== true || result.verified !== true) throw new Error('פתיחת העסק לא הושלמה במלואה. אפשר לנסות שוב.');

    const supabase = getSupabase();
    const metadataResult = await supabase.auth.updateUser({ data: { booking_signup: null } });
    if (metadataResult.error) throw new Error('פתיחת העסק אומתה אך סימון ההשלמה לא נשמר. יש להיכנס מחדש.');

    try { localStorage.removeItem('mybooking-three-step-onboarding'); } catch {}
    return { alreadyCompleted: result.alreadyCompleted === true, profileId: result.profileId };
  })();

  pendingSignupRequests.set(accessToken, request);
  try {
    return await request;
  } finally {
    pendingSignupRequests.delete(accessToken);
  }
}

export default function Home() {
  const router = useRouter();
  const [mode, setMode] = useState<AuthMode>('login');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [message, setMessage] = useState<Message>(null);
  const [wizardComplete,setWizardComplete]=useState<WizardDraft|null>(null);

  useEffect(() => {
    let unsubscribe = () => {};

    try {
      const supabase = getSupabase();
      if (window.location.hash.includes('access_token=')) {
        const hashParams = new URLSearchParams(window.location.hash.slice(1));
        const accessToken = hashParams.get('access_token');
        const refreshToken = hashParams.get('refresh_token');
        if (accessToken && refreshToken) {
          void supabase.auth.setSession({ access_token: accessToken, refresh_token: refreshToken }).then(async (result: { data: { session: Session | null }; error: unknown }) => {
            const { data, error } = result;
            if (error || !data.session?.user) return;
            window.history.replaceState(null, '', window.location.pathname);
            try {
              const pendingDraft=sanitizeOnboardingDraft(data.session.user.user_metadata?.booking_signup?.onboarding_draft);
              const completion=await completePendingSignup(data.session.user, data.session.access_token);
              window.history.replaceState(null, '', window.location.pathname);
              if(pendingDraft&&!completion.alreadyCompleted){
                setMode('signup');
                setWizardComplete({...pendingDraft,businessType:pendingDraft.businessType==='beauty'?'beauty':'barber',services:pendingDraft.services.map((service:{key:string;name:string;duration:number;price:number})=>({...service,key:service.key||'service'}))});
              }else{
                router.replace('/panel');
              }
            } catch (profileError) {
              setMessage({ type: 'error', text: profileError instanceof Error ? profileError.message : 'פתיחת העסק לא הושלמה.' });
            }
          });
        }
      }
      const { data } = supabase.auth.onAuthStateChange(async (event: AuthChangeEvent, session: Session | null) => {
        if (event === 'PASSWORD_RECOVERY') {
          setMode('recovery');
          setPassword('');
          setMessage({ type: 'success', text: 'בחרי סיסמה חדשה לחשבון העסק.' });
          return;
        }
        if (event === 'SIGNED_IN' && session?.user && !window.location.hash.includes('access_token=')) {
          return;
        }
      });
      unsubscribe = () => data.subscription.unsubscribe();
    } catch {
      // The submit handler reports missing Supabase configuration.
    }

    return unsubscribe;
  }, [router]);

  const handleWizardSubmit = async (draft: WizardDraft,email:string,password:string) => {
    setLoading(true); setMessage(null);
    try {
      const supabase=getSupabase();
      const cleanSlug=draft.slug.toLowerCase().trim();
      const sanitized=sanitizeOnboardingDraft(draft);
      if(!sanitized) throw new Error('פרטי ההשלמה אינם תקינים.');
      const response=await fetch('/api/auth/signup',{method:'POST',headers:{'content-type':'application/json'},cache:'no-store',body:JSON.stringify({email,password,bookingSignup:{business_name:draft.businessName.trim(),slug:cleanSlug,business_type:draft.businessType,onboarding_draft:sanitized}})});
      const result=await response.json();
      if(!response.ok) throw new Error(result.error||'לא ניתן ליצור את החשבון כרגע.');
      if(!result.user?.id) throw new Error('לא ניתן ליצור את החשבון כרגע.');
      if(result.hasSession&&result.accessToken&&result.refreshToken){
        const sessionResult=await supabase.auth.setSession({access_token:result.accessToken,refresh_token:result.refreshToken});
        if(sessionResult.error||!sessionResult.data.session?.user) throw new Error('החשבון נוצר אך ההתחברות לא נשמרה.');
        await completePendingSignup(sessionResult.data.session.user,sessionResult.data.session.access_token);
        try{localStorage.removeItem('mybooking-three-step-onboarding')}catch{}
        setWizardComplete(draft);
        setLoading(false);
        return;
      }
      setMode('login'); setEmail(email); setPassword(''); setMessage({type:'success',text:'החשבון נוצר. יש לאמת את הדוא״ל ולהתחבר כדי להשלים ולוודא את פתיחת העסק.'});
    } catch(error){setMessage({type:'error',text:error instanceof Error?error.message:'לא ניתן להשלים את פתיחת העסק.'});}
    finally{setLoading(false)}
  };

  const switchMode = (nextMode: AuthMode) => {
    setMode(nextMode);
    setPassword('');
    setMessage(null);
  };

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setLoading(true);
    setMessage(null);

    try {
      const supabase = getSupabase();

      if (mode === 'login') {
        const loginResponse = await fetch('/api/auth/login', {
          method: 'POST',
          headers: { 'content-type': 'application/json' },
          cache: 'no-store',
          body: JSON.stringify({ email, password }),
        });
        const loginResult = await loginResponse.json();
        if (!loginResponse.ok) throw new Error(loginResult.error || 'התחברות נכשלה. נסי שוב.');
        const pendingDraft=sanitizeOnboardingDraft(loginResult.user?.user_metadata?.booking_signup?.onboarding_draft);
        const loginSession = await supabase.auth.setSession({ access_token: loginResult.accessToken, refresh_token: loginResult.refreshToken });
        if (loginSession.error) console.error('beauty_login_set_session_error',{code:loginSession.error.code||null,message:loginSession.error.message||null,status:loginSession.error.status||null});
        if (loginSession.error || !loginSession.data.session?.user) {
          throw new Error('ההתחברות לא נשמרה. יש להתחבר שוב.');
        }
        const completion=await completePendingSignup(loginSession.data.session.user, loginSession.data.session.access_token);
        if(pendingDraft&&!completion.alreadyCompleted){
          const type: 'barber'|'beauty'=pendingDraft.businessType==='beauty'?'beauty':'barber';
          setMode('signup');
          setWizardComplete({
            ...pendingDraft,
            businessType:type,
            services:pendingDraft.services.map((service: {key:string;name:string;duration:number;price:number})=>({...service,key:service.key||'service'})),
          });
          try{localStorage.removeItem('mybooking-three-step-onboarding')}catch{}
          setMessage(null);
        }else{
          setMessage({ type: 'success', text: 'התחברת בהצלחה. מעבירים אותך לניהול העסק...' });
          router.replace('/panel');
        }
      } else if (mode === 'forgot') {
        const { error } = await supabase.auth.resetPasswordForEmail(email, {
          redirectTo: `${window.location.origin}/`,
        });
        if (error) throw error;
        setMessage({ type: 'success', text: 'אם החשבון קיים, נשלח אליו קישור לאיפוס הסיסמה.' });
      } else {
        const { error } = await supabase.auth.updateUser({ password });
        if (error) throw error;
        setMode('login');
        setPassword('');
        setMessage({ type: 'success', text: 'הסיסמה עודכנה. אפשר להתחבר עכשיו.' });
      }
    } catch (error) {
      setMessage({
        type: 'error',
        text: error instanceof Error ? error.message : 'אירעה שגיאה. נסי שוב.',
      });
    } finally {
      setLoading(false);
    }
  };

  const title = mode === 'signup'
    ? 'פותחים עסק חדש'
    : mode === 'forgot'
      ? 'איפוס סיסמה'
      : mode === 'recovery'
        ? 'סיסמה חדשה'
        : 'התחברות למערכת';

  const description = mode === 'signup'
    ? 'פרטי העסק וחשבון הגישה שלך'
    : mode === 'forgot'
      ? 'נשלח קישור לאיפוס לכתובת הדוא״ל של החשבון'
      : mode === 'recovery'
        ? 'בחרי סיסמה חדשה לחשבון העסק'
        : 'כל מה שצריך לניהול העסק, במקום אחד';

  return (
    <main id="main-content" tabIndex={-1}
      dir="rtl"
      className="relative isolate flex min-h-svh items-center justify-center overflow-hidden bg-[#f7f2ee] px-4 py-10 text-[#321b22]"
      style={{
        backgroundImage: 'radial-gradient(ellipse at 14% 16%, rgba(226, 194, 183, 0.35), transparent 34%), radial-gradient(ellipse at 88% 84%, rgba(222, 204, 181, 0.28), transparent 33%), linear-gradient(145deg, #faf7f3 0%, #f4ebe7 52%, #f8f3ed 100%)',
      }}
    >
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 -z-10 opacity-[0.16] [background-image:linear-gradient(rgba(96,49,61,0.08)_1px,transparent_1px),linear-gradient(90deg,rgba(96,49,61,0.08)_1px,transparent_1px)] [background-size:72px_72px] [mask-image:linear-gradient(to_bottom,black,transparent_75%)]" />

      <section className="w-full max-w-[430px]">
        <header className="mb-7 text-center sm:mb-8">
          <div className="mx-auto mb-5 grid size-[76px] place-items-center rounded-full border border-[#d8c7bb] bg-[#fffdfb]/85 shadow-[0_10px_28px_rgba(75,35,46,0.10)] ring-4 ring-white/40">
            <span dir="ltr" aria-label="MyBooking" className="text-lg font-bold text-[#552034]">MB</span>
          </div>
          <p className="mb-3 text-[0.625rem] font-semibold uppercase tracking-[0.2em] text-[#755f64]" dir="ltr">
            MyBooking
          </p>
          <h1 className="text-[1.875rem] font-semibold leading-tight text-[#4c1b2b] sm:text-[2.125rem]">
            ניהול העסק שלך, במקום אחד
          </h1>
          <p className="mt-2 text-sm leading-6 text-[#76656a]">תורים, לקוחות, שירותים ו-Smart Fill</p>
        </header>

        <div className="overflow-hidden rounded-[24px] border border-[#e7d9d1] bg-[#fffdfb]/95 shadow-[0_24px_70px_rgba(69,32,43,0.13)] backdrop-blur-sm">
          <div className="h-[3px] bg-gradient-to-l from-[#ad8262] via-[#ead8ca] to-[#5a2032]" />
          <div className="p-6 sm:p-8">
            <div className="mb-6 text-right">
              <p className="mb-1 text-[0.6875rem] font-medium text-[#755f64]">אזור לבעלי ובעלות עסקים</p>
              <h2 className="text-xl font-semibold text-[#3f1b26]">{title}</h2>
              <p className="mt-1 text-xs leading-5 text-[#755f64]">{description}</p>
            </div>

            {message && (
              <div
                role={message.type === 'error' ? 'alert' : 'status'}
                className={`mb-5 rounded-xl border px-4 py-3 text-sm leading-6 ${message.type === 'error' ? 'border-[#e8c5c5] bg-[#fff4f2] text-[#8a3540]' : 'border-[#d9e5d8] bg-[#f5f8f2] text-[#48634b]'}`}
              >
                {message.text}
              </div>
            )}

            {mode==='signup' && wizardComplete ? (
              <section className="space-y-5 text-center" aria-live="polite">
                <div className="mx-auto grid size-16 place-items-center rounded-full bg-[#edf2e9] text-2xl text-[#315145]">✓</div>
                <div><h3 className="text-xl font-bold text-[#4c2031]">העסק שלך מוכן!</h3><p className="mt-2 text-sm leading-6 text-[#806d70]">{wizardComplete.businessName} · עמוד ההזמנות נוצר</p></div>
                <a href={`/${encodeURIComponent(wizardComplete.slug)}`} target="_blank" rel="noopener noreferrer" className="block min-h-12 w-full rounded-xl bg-[#5a2439] px-4 py-3 text-sm font-bold text-white">לצפייה בעמוד לקוח</a>
                <div className="grid grid-cols-2 gap-2"><button type="button" onClick={async()=>{try{await navigator.clipboard.writeText(`${window.location.origin}/${encodeURIComponent(wizardComplete.slug)}`);setMessage({type:'success',text:'קישור ההזמנות הועתק.'})}catch{setMessage({type:'error',text:'לא ניתן להעתיק את הקישור.'})}}} className="min-h-12 rounded-xl border border-[#d9c8bd] px-3 text-sm font-bold">העתקת קישור</button><button type="button" onClick={()=>{const url=`${window.location.origin}/${encodeURIComponent(wizardComplete.slug)}`;if(navigator.share)void navigator.share({title:wizardComplete.businessName,url}).catch(()=>{});else window.open(url,'_blank','noopener,noreferrer')}} className="min-h-12 rounded-xl border border-[#d9c8bd] px-3 text-sm font-bold">שיתוף</button></div>
                <button type="button" onClick={()=>router.replace('/panel')} className="min-h-12 w-full rounded-xl border border-[#5a2439] px-4 text-sm font-bold text-[#5a2439]">כניסה ללוח הבעלים</button>
              </section>
            ) : mode==='signup' ? (
              <BusinessOnboardingWizard onSubmit={handleWizardSubmit} loading={loading} message={message?.text||''} />
            ) : (
            <form onSubmit={handleSubmit} className="space-y-4">
              <div>
                <label htmlFor="email" className="mb-1.5 block text-xs font-semibold text-[#5c454b]">כתובת אימייל</label>
                <input
                  id="email"
                  type="email"
                  autoComplete="email"
                  required
                  value={email}
                  onChange={event => setEmail(event.target.value)}
                  className="auth-input text-left"
                  dir="ltr"
                  placeholder="name@example.com"
                />
              </div>

              {mode !== 'forgot' && (
                <div>
                  <div className="mb-1.5 flex items-center justify-between gap-3">
                    <label htmlFor="password" className="block text-xs font-semibold text-[#5c454b]">
                      {mode === 'recovery' ? 'סיסמה חדשה' : 'סיסמה'}
                    </label>
                    {mode === 'login' && (
                      <button type="button" onClick={() => switchMode('forgot')} className="text-xs font-medium text-[#8a5f62] underline decoration-[#d9c2b8] underline-offset-4 hover:text-[#5a2032]">
                        שכחת סיסמה?
                      </button>
                    )}
                  </div>
                  <input
                    id="password"
                    type="password"
                    autoComplete={mode === 'login' ? 'current-password' : 'new-password'}
                    required
                    minLength={6}
                    value={password}
                    onChange={event => setPassword(event.target.value)}
                    className="auth-input text-left"
                    dir="ltr"
                    placeholder="לפחות 6 תווים"
                  />
                </div>
              )}

              <button
                type="submit"
                disabled={loading}
                className="mt-2 w-full rounded-xl bg-[#552034] px-5 py-3.5 text-sm font-semibold text-white shadow-[0_10px_24px_rgba(85,32,52,0.20)] transition duration-200 hover:-translate-y-0.5 hover:bg-[#64283e] hover:shadow-[0_14px_28px_rgba(85,32,52,0.25)] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] focus-visible:ring-offset-2 disabled:translate-y-0 disabled:cursor-wait disabled:opacity-65"
              >
                {loading ? 'מעבדת את הבקשה...' : mode === 'login' ? 'התחברות' : mode === 'forgot' ? 'שליחת קישור לאיפוס' : 'עדכון סיסמה'}
              </button>
            </form>
            )}

            <div className="mt-6 border-t border-[#eee4de] pt-5 text-center text-sm">
              {mode === 'login' ? (
                <p className="text-[#79686c]">
                  עדיין אין לך חשבון?{' '}
                  <button type="button" onClick={() => switchMode('signup')} className="font-semibold text-[#64283e] underline decoration-[#d5bcae] underline-offset-4 hover:text-[#4c1b2b]">
                    פתיחת עסק חדש
                  </button>
                </p>
              ) : (
                <button type="button" onClick={() => switchMode('login')} className="font-semibold text-[#64283e] underline decoration-[#d5bcae] underline-offset-4 hover:text-[#4c1b2b]">
                  חזרה להתחברות
                </button>
              )}
            </div>
          </div>
        </div>
      </section>
    </main>
  );
}
