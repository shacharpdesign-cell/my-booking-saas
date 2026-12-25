'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';

const industries = [
  {
    id: 'barber',
    name: 'מספרה וספרות',
    english: 'Hair Salon',
    description: 'תורים מדויקים, לקוחות חוזרים ו-Smart Fill שממלא את היומן.',
    accent: '#765840',
    image: 'https://images.unsplash.com/photo-1560066984-138dadb4c035?auto=format&fit=crop&w=1200&q=88',
  },
  {
    id: 'beauty',
    name: 'יופי וקוסמטיקה',
    english: 'Beauty & Cosmetics',
    description: 'טיפולים, זמינות והמלצות חכמות במסע לקוח רגוע ומדויק.',
    accent: '#806858',
    image: 'https://images.unsplash.com/photo-1570172619644-dfd03ed5d881?auto=format&fit=crop&w=1200&q=88',
  },
  {
    id: 'wellness',
    name: 'רפואה משלימה',
    english: 'Wellness',
    description: 'טיפולים, פגישות ומעקב לקוחות בתחום הרפואה המשלימה.',
    accent: '#56705f',
    image: 'https://images.unsplash.com/photo-1544161515-4ab6ce6db874?auto=format&fit=crop&w=1200&q=88',
  },
  {
    id: 'fit',
    name: 'סטודיו פיטנס קבוצתי',
    english: 'Fitness Studio',
    description: 'שיעורים קבוצתיים, קיבולת משתתפים והרשמות.',
    accent: '#315145',
    image: 'https://images.unsplash.com/photo-1534438327276-14e5300c3a48?auto=format&fit=crop&w=1200&q=88',
  },

];

export default function SalesLanding() {
  const [businessName, setBusinessName] = useState('');
  const [leadName, setLeadName] = useState('');
  const [leadBusinessName, setLeadBusinessName] = useState('');
  const [leadEmail, setLeadEmail] = useState('');
  const [leadPhone, setLeadPhone] = useState('');
  const [leadConsent, setLeadConsent] = useState(false);
  const [scenarioIndustry, setScenarioIndustry] = useState('barber');
  const [scenarioStep, setScenarioStep] = useState(0);
  const [leadSubmitted, setLeadSubmitted] = useState(false);
  const contactUrl = process.env.NEXT_PUBLIC_SALES_CONTACT_URL || '';
  const normalizedName = useMemo(() => businessName.trim().slice(0, 120), [businessName]);

  function demoUrl(industry, view = 'customer') {
    const params = new URLSearchParams({ industry, sales: '1', view });
    if (normalizedName) params.set('name', normalizedName);
    return `/demo?${params.toString()}`;
  }

  return (
    <main dir="rtl" className="min-h-svh bg-[#f4f0e8] text-[#38282d]">
      <section className="relative min-h-[78svh] overflow-hidden bg-[#201d1b] text-white">
        <div
          className="absolute inset-0 bg-cover bg-center"
          style={{ backgroundImage: "linear-gradient(90deg, rgba(32,29,27,.92) 0%, rgba(32,29,27,.62) 55%, rgba(32,29,27,.18) 100%), url('https://images.unsplash.com/photo-1524758631624-e2822e304c36?auto=format&fit=crop&w=1800&q=88')" }}
          role="img"
          aria-label="עסקים ובעלי עסקים משתמשים במערכת ניהול ייעודית"
        />
        <div className="relative mx-auto flex min-h-[78svh] max-w-[1180px] flex-col justify-end px-5 pb-12 pt-16 sm:px-8 sm:pb-16">
          <p className="text-[11px] font-bold tracking-[0.22em] text-[#d7c2a6]">MYBOOKING · DEMO</p>
          <h1 className="mt-5 max-w-[760px] text-5xl font-black leading-[0.98] sm:text-7xl">
            פחות התעסקות. יותר לקוחות. יותר צמיחה.
          </h1>
          <p className="mt-6 max-w-[590px] text-base leading-8 text-white/78 sm:text-lg">
            תורים, לקוחות, צמיחה וקיבולת ניהול אחד. הציגו את חוויית העסק שלכם במגוון שלושה תחומים.
          </p>
          <a href="https://wa.me/972545810415?text=%D9%94%D8%AE%D0%9F%D8%99%D8%AA%D8%AA%D9%94" target="_blank" rel="noopener noreferrer" className="mt-6 min-h-12 self-start rounded-xl border border-white/30 px-5 py-3 text-sm font-bold text-white">לתיאום הדגמה אישית</a>

          <div className="mt-8 max-w-[620px] rounded-2xl border border-white/15 bg-black/25 p-4 backdrop-blur-md sm:p-5">
            <label htmlFor="demo-business-name" className="block text-xs font-bold text-white/82">שם המסחרי להדגמה</label>
            <div className="mt-2 flex flex-col gap-2 sm:flex-row">
              <input
                id="demo-business-name"
                maxLength={120}
                value={businessName}
                onChange={(event) => setBusinessName(event.target.value)}
                placeholder="לדוגמה: הסטודיו של נועה"
                className="min-h-12 min-w-0 flex-1 rounded-xl border border-white/20 bg-white/10 px-4 text-sm text-white outline-none placeholder:text-white/45 focus:border-white/50"
              />
              <a href={demoUrl('barber')}
                className="grid min-h-12 place-items-center rounded-xl bg-[#f2e8d8] px-5 text-sm font-black text-[#30251f] transition hover:bg-white"
              >
                צפייה בהדגמה
              </a>
            </div>
          </div>
        </div>
      </section>

      <section className="mx-auto max-w-[1180px] px-5 py-12 sm:px-8 sm:py-16">
        <div className="mb-8 flex items-end justify-between gap-4">
          <div>
            <p className="text-xs font-bold tracking-[0.16em] text-[#987a64]">בחרו תחום</p>
            <h2 className="mt-2 text-3xl font-black text-[#4c2031] sm:text-5xl">איזה עסק מדגימים?</h2>
          </div>
          <p className="hidden max-w-[300px] text-sm leading-6 text-[#78666a] sm:block">כל הדגמה פועלת בדפדפן בלבד ומוגנת מבקשות אמיתיות.</p>
        </div>

        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {industries.map((industry) => (
            <article key={industry.id} className="group overflow-hidden rounded-2xl border border-[#dfd3c7] bg-[#fffdf8] shadow-[0_14px_40px_rgba(75,58,48,.07)]">
              <div className="relative h-56 overflow-hidden">
                <div
                  className="absolute inset-0 bg-cover bg-center transition duration-700 group-hover:scale-[1.03]"
                  style={{ backgroundImage: `linear-gradient(180deg, rgba(32,29,27,.05), rgba(32,29,27,.75)), url('${industry.image}')` }}
                  role="img"
                  aria-label={industry.english}
                />
                <p className="absolute bottom-4 right-4 text-[10px] font-black tracking-[0.18em] text-white" dir="ltr">{industry.english}</p>
              </div>
              <div className="p-5">
                <h3 className="text-xl font-black text-[#4c2031]">{industry.name}</h3>
                <p className="mt-2 min-h-12 text-sm leading-6 text-[#78666a]">{industry.description}</p>
                <div className="mt-5 grid grid-cols-2 gap-2">
                  <Link href={demoUrl(industry.id, 'customer')} className="grid min-h-12 place-items-center rounded-xl border border-[#cdbdad] px-3 text-sm font-bold text-[#5d4233]">{industry.id==='barber'?'הזמנת תספורת':industry.id==='beauty'?'קביעת טיפול':industry.id==='wellness'?'הזמנת פגישה':'הרשמה לשיעור'}</Link>
                  <Link href={demoUrl(industry.id, 'owner')} className="grid min-h-12 place-items-center rounded-xl px-3 text-sm font-bold text-white" style={{ backgroundColor: industry.accent === '#c9f34a' ? '#315145' : industry.accent }}>{industry.id==='barber'?'ניהול יומן המספרה':industry.id==='beauty'?'ניהול קליניקת היופי':industry.id==='wellness'?'ניהול הקליניקה':'ניהול שיעורים ומשתתפים'}</Link>
                  <p className="col-span-2 text-center text-[10px] leading-5 text-[#806d70]">הדגמה חופשית · ללא חיוב וללא קביעת תור אמיתי</p>
                </div>
              </div>
            </article>
          ))}
        </div>

        <section className="mt-12 rounded-2xl border border-[#dfd3c7] bg-[#fffdf8] p-5 sm:p-8" aria-label="דגמת הזדמנויות לצמיחה">
          <div className="flex flex-wrap items-end justify-between gap-4">
            <div><p className="text-xs font-bold text-[#987a64]">דגמה מבוססת נתונים</p><h2 className="mt-2 text-2xl font-black text-[#4c2031]">ראה איך מקום שהתפנה חוזר להניב ערך</h2></div>
            <label className="text-xs font-bold">תחום הדגמה<select aria-label="תחום הדגמה" value={scenarioIndustry} onChange={(event)=>{setScenarioIndustry(event.target.value);setScenarioStep(0)}} className="mt-1 min-h-11 rounded-xl border border-[#dfcfc5] px-3"><option value="barber">מספרה</option><option value="beauty">ביוטי</option><option value="wellness">רפואה משלימה</option><option value="fit">פיטנס קבוצתי</option></select></label>
          </div>
          <div className="mt-5 grid gap-2 sm:grid-cols-4">{[scenarioIndustry==='fit'?'הרשמה בוטלה בשיעור':'תור בוטל ביומן','נמצא לקוח מתאים','הצעת שעה זמינה','אישור ומילוי התור'].map((label,index)=><article key={label} className={`rounded-xl border p-3 text-xs font-bold ${scenarioStep>=index?'border-[#315145] bg-[#edf2e9] text-[#315145]':'border-[#eadbd2] bg-white text-[#806d70]'}`}><span className="ml-2">{index+1}</span>{label}</article>)}</div>
          <div className="mt-4 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4 text-sm leading-7">
            {scenarioStep===0&&<p>{scenarioIndustry==='fit'?<><strong>אורי כהן</strong> ביטל את ההרשמה בשיעור. המקום התפנה ונוסף לסינון קיבולת.</>:<><strong>דניאל אלון</strong> ביטל תור ביומן. המועד התפנה ונוסף לסינון ביטולים.</>}</p>}
            {scenarioStep===1&&<p>נמצאה התאמה לרשימת המתנה: <strong>מאיה לוי</strong>, בהתאם לשירות ולחלון הזמינות.</p>}
            {scenarioStep===2&&<p>הבעלים מאשר הצעה מוגבלת בזמן ל־<strong>מאיה לוי</strong>. ההצגה כאן היא דמו בלבד.</p>}
            {scenarioStep===3&&<><p>מאיה לוי אישרה את ההצעה והתור עודכן כמולא בדמו.</p><strong className="block text-[#315145]">הכנסה משוערת שנשמרה: ₪180</strong></>}
            {scenarioStep<3&&<button type="button" onClick={()=>setScenarioStep((step)=>Math.min(3,step+1))} className="mt-3 min-h-11 rounded-xl bg-[#5a2439] px-4 text-sm font-bold text-white">{scenarioStep===0?'איתור לקוח מתאים':scenarioStep===1?'צפייה בהצעה':'אישור לקוח בדמו'}</button>}
            {scenarioStep>0&&<button type="button" onClick={()=>setScenarioStep(0)} className="mt-3 mr-2 min-h-11 rounded-xl border border-[#dfcfc5] px-4 text-sm font-bold">התחלה מחדש</button>}
          </div>
          <p class="mt-3 text-xs text-[#806d70]">הדגמה סימולטיבית בלבד · נתונים ולידים אינם אמיתיים</p>
        </section>

        <section className="mt-12 flex flex-col items-center justify-between gap-5 rounded-2xl border border-[#dfd3c7] bg-[#fffdf8] px-5 py-7 text-center sm:flex-row sm:px-8 sm:text-right">
          <div>
            <p className="text-xs font-bold text-[#987a64]">מעוניינים להיכנס לאוויר?</p>
            <h2 className="mt-2 text-2xl font-black text-[#4c2031]">ספרו לנו על העסק שלכם</h2>
          </div>
          {contactUrl ? (
            <a href={contactUrl} target="_blank" rel="noreferrer" className="min-h-12 rounded-xl bg-[#5a2439] px-6 py-3 text-sm font-black text-white">יצירת קשר</a>
          ) : (
            <form onSubmit={(event) => {
              event.preventDefault();
              if (!leadName.trim() || !leadBusinessName.trim() || !leadConsent) return;
              try { sessionStorage.setItem('mybooking-sales-lead-demo-v1', JSON.stringify({ name: leadName.trim(), email: leadEmail.trim(), phone: leadPhone.trim(), consent: true, createdAt: new Date().toISOString() })); } catch {}
              setLeadSubmitted(true);
            }} className="grid w-full gap-2 sm:max-w-[620px] sm:grid-cols-3">
              <input required maxLength={120} value={leadName} onChange={event=>setLeadName(event.target.value)} aria-label="שם מלא" placeholder="שם מלא" className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-sm" />
              <input required maxLength={120} value={leadBusinessName} onChange={event=>setLeadBusinessName(event.target.value)} aria-label="שם העסק" placeholder="שם העסק" className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-sm" />
              <input type="email" value={leadEmail} onChange={event=>setLeadEmail(event.target.value)} aria-label="אימייל לפרטי קשר" placeholder="אימייל" dir="ltr" className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-left text-sm" />
              <input type="tel" value={leadPhone} onChange={event=>setLeadPhone(event.target.value)} aria-label="טלפון" placeholder="טלפון" dir="ltr" className="min-h-11 rounded-xl border border-[#dfcfc5] px-3 text-left text-sm" />
              <button type="submit" disabled={!leadName.trim() || !leadBusinessName.trim() || !leadConsent} className="min-h-11 rounded-xl bg-[#5a2439] px-4 text-sm font-bold text-white disabled:opacity-50">בואו נתאם הדגמה אישית</button>
              <label htmlFor="sales-lead-consent" className="sm:col-span-3 flex items-start gap-2 text-xs text-[#78666a]"><input id="sales-lead-consent" type="checkbox" aria-label="אני מאשר/ת שמירה בדמו לצורך ההדגמה" checked={leadConsent} onChange={event=>setLeadConsent(event.target.checked)} /><span>אני מאשר/ת שמירה בדמו לצורך ההדגמה. לא נשלחת בקשה אמיתית.</span></label>
              {leadSubmitted && <p role="status" className="sm:col-span-3 text-xs font-bold text-[#48634b]">ההדגמה מוגדרת: הפרטים נשמרו בדפדפן הדמו בלבד. לא נשלחה הודעה אמיתית ולא הוגדר WhatsApp אמיתי.</p>}
            </form>
          )}
        </section>
      </section>
    </main>
  );
}
