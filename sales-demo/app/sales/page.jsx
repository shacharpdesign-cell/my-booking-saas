'use client';

import Link from 'next/link';
import { useState } from 'react';
import { buildSalesInquiryMessage, buildWhatsAppUrl } from '../../lib/whatsapp.mjs';
import styles from './page.module.css';

const industries = [
  { id:'barber', name:'מספרה וספרות', english:'BARBER', description:'ניהול תורים, לקוחות וחזרת לקוחות.', ownerLabel:'ניהול יומן המספרה', customerLabel:'הזמנת תספורת', image:'https://images.unsplash.com/photo-1560066984-138dadb4c035?auto=format&fit=crop&w=900&q=88' },
  { id:'beauty', name:'יופי וקוסמטיקה', english:'BEAUTY', description:'טיפולים, זמינות והמלצות חכמות.', ownerLabel:'ניהול קליניקת היופי', customerLabel:'קביעת טיפול', image:'https://images.unsplash.com/photo-1570172619644-dfd03ed5d881?auto=format&fit=crop&w=900&q=88' },
  { id:'wellness', name:'רפואה משלימה', english:'WELLNESS', description:'קביעת טיפול וחוויה אישית ללקוח.', ownerLabel:'ניהול הקליניקה', customerLabel:'הזמנת פגישה', image:'https://images.unsplash.com/photo-1544161515-4ab6ce6db874?auto=format&fit=crop&w=900&q=88' },
  { id:'fit', name:'סטודיו פיטנס קבוצתי', english:'FITNESS', description:'שיעורים, קיבולת והרשמות במקום אחד.', ownerLabel:'ניהול שיעורים ומשתתפים', customerLabel:'הרשמה לשיעור', image:'https://images.unsplash.com/photo-1534258936925-c58bed479fcb?auto=format&fit=crop&w=900&q=88' },
];

export default function SalesLanding() {
  const salesWhatsApp = buildWhatsAppUrl(buildSalesInquiryMessage());
  const [scenarioIndustry,setScenarioIndustry] = useState('barber');
  const [scenarioStep,setScenarioStep] = useState(0);
  const scenarioIsFitness = scenarioIndustry === 'fit';
  const recoveredRevenue = 180;
  const scenarioSlot = scenarioIsFitness ? 'היום 18:30 · Power Reformer' : 'היום 10:30 · טיפול שנבחר מראש';
  const cancellingCustomer = scenarioIsFitness ? 'אורי כהן' : 'דניאל אלון';
  const waitlistName = scenarioIsFitness ? 'נועה ברק' : 'מאיה לוי';
  const [lead,setLead] = useState({ fullName:'', businessName:'', phone:'', industry:'barber', consent:false, website:'' });
  const [leadStatus,setLeadStatus] = useState({ type:'idle', message:'' });
  const [startedAt] = useState(() => Date.now());

  async function submitLead(event) {
    event.preventDefault();
    if (lead.website) return;
    if (!lead.fullName.trim() || !lead.businessName.trim()) {
      setLeadStatus({ type:'error', message:'יש למלא שם מלא ושם עסק.' });
      return;
    }
    const phoneDigits = lead.phone.replace(/[^0-9]/g,'');
    if (phoneDigits.length < 9) {
      setLeadStatus({ type:'error', message:'יש להזין מספר טלפון תקין.' });
      return;
    }
    if (!lead.consent) {
      setLeadStatus({ type:'error', message:'יש לאשר יצירת קשר לגבי ההדגמה.' });
      return;
    }
    setLeadStatus({ type:'loading', message:'שולחים את הפרטים...' });
    try {
      const response = await fetch('/api/leads',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({...lead,startedAt})});
      const result = await response.json().catch(()=>({}));
      if (!response.ok) throw new Error(result.error || 'לא ניתן לשלוח כרגע. ניתן לפנות אלינו ב-WhatsApp.');
      setLeadStatus({ type:'success', message:'הפרטים נשלחו. נחזור אליכם לשיחה.' });
    } catch (error) {
      setLeadStatus({ type:'error', message:error instanceof Error ? error.message : 'לא ניתן לשלוח כרגע.' });
    }
  }

  return (
    <main dir="rtl" className={styles.page}>
      <header className={styles.header}>
        <Link href="/sales" className={styles.brand} aria-label="MyBooking">
          <span className={styles.brandMark}>MB</span>
          <strong className={styles.brandName}>MyBooking</strong>
        </Link>
        <a className={styles.headerCta} href={salesWhatsApp} target="_blank" rel="noopener noreferrer">
          לתיאום הדגמה אישית
        </a>
      </header>

      <section className={styles.hero}>
        <div className={styles.heroInner}>
          <p className={styles.eyebrow}>היומן מתמלא. העסק צומח.</p>
          <h1>פחות התעסקות. יותר לקוחות. יותר צמיחה.</h1>
          <p className={styles.heroText}>מערכת חכמה לניהול תורים, לקוחות והזדמנויות עסקיות — הכל במקום אחד.</p>
        </div>
      </section>

      <section className={styles.industrySection} aria-label="תחומי עסק והדגמות">
        <div className={styles.industryGrid}>
          {industries.map((industry) => {
            const demoIndustry = industry.id === 'fit' ? 'fit' : industry.id;
            const ownerUrl = `/demo?industry=${demoIndustry}&sales=1&view=owner`;
            const customerUrl = `/demo?industry=${demoIndustry}&sales=1&view=customer`;

            return (
              <article className={styles.industryCard} key={industry.id}>
                <div className={styles.industryImage} style={{ backgroundImage:`url('${industry.image}')` }}>
                  <span className={styles.industryEnglish}>{industry.english}</span>
                </div>
                <div className={styles.industryBody}>
                  <h2 className={styles.industryTitle}>{industry.name}</h2>
                  <p className={styles.industryDescription}>{industry.description}</p>
                  <div className={styles.actions}>
                    <a className={styles.primaryAction} href={ownerUrl}>{industry.ownerLabel}</a>
                    <a className={styles.secondaryAction} href={customerUrl}>{industry.customerLabel}</a>
                    <p className={styles.demoReassurance}>הדגמה חופשית · ללא חיוב וללא קביעת תור אמיתי</p>
                  </div>
                </div>
              </article>
            );
          })}
        </div>
      </section>

      <section className={styles.growthSection} aria-label="דגמת הזדמנויות לצמיחה">
        <div className={styles.growthHeader}>
          <div>
            <p className={styles.eyebrow}>דגמה מבוססת נתונים</p>
            <h2>ראה איך מקום שהתפנה חוזר להניב ערך</h2>
          </div>
          <label className={styles.scenarioSelect}>
            תחום הדגמה
            <select value={scenarioIndustry} onChange={(event)=>{setScenarioIndustry(event.target.value);setScenarioStep(0)}}>
              <option value="barber">מספרה</option>
              <option value="beauty">ביוטי</option>
              <option value="wellness">רפואה משלימה</option>
              <option value="fit">פיטנס קבוצתי</option>
            </select>
          </label>
        </div>
        <div className={styles.growthSteps}>
          <article className={scenarioStep>=0?styles.growthStepActive:styles.growthStep}><span>1</span><p>{scenarioIsFitness?'הרשמה בוטלה בשיעור':'תור בוטל ביומן'}</p></article>
          <article className={scenarioStep>=1?styles.growthStepActive:styles.growthStep}><span>2</span><p>נמצא לקוח ברשימת המתנה</p></article>
          <article className={scenarioStep>=2?styles.growthStepActive:styles.growthStep}><span>3</span><p>{scenarioIsFitness?'הצעת מקום בשיעור':'הצעת שעה זמינה'}</p></article>
          <article className={scenarioStep>=3?styles.growthStepActive:styles.growthStep}><span>4</span><p>אישור ו {scenarioIsFitness?'מילוי השיעור':'מילוי התור'}</p></article>
        </div>
        <div className={styles.growthResult}>
          {scenarioStep===0&&<p><strong>{cancellingCustomer}</strong> בוטל את {scenarioSlot}. המועד התפנה ביומן ונוסף לסינון ביטולים.</p>}
          {scenarioStep===1&&<p>נמצאה התאמה לרשימת המתנה: <strong>{waitlistName}</strong>, בהתאם לשירות ולחלון הזמינות. הסכמה מתקבלת מראש.</p>}
          {scenarioStep===2&&<p>הבעלים מאשר הצעה מוגבלת בזמן ל־<strong>{waitlistName}</strong>: <strong>{scenarioSlot}</strong>. ההצגה כאן היא דמו בלבד.</p>}
          {scenarioStep===3&&<><p>{waitlistName} אישר את ההצעה. התור עודכן ליומן כמולא, והביטול חולק למקום שעודכן.</p><strong className={styles.recoveredRevenue}>הכנסה משוערת שנשמרה: ₪{recoveredRevenue}</strong></>}
          <div className={styles.growthActions}>
            {scenarioStep<3&&<button type="button" onClick={()=>setScenarioStep(current=>Math.min(3,current+1))} className={styles.growthPrimary}>{scenarioStep===0?'איתור לקוח מתאים':scenarioStep===1?'צפייה בהצעה':'אישור לקוח בדמו'}</button>}
            {scenarioStep>0&&<button type="button" onClick={()=>setScenarioStep(0)} className={styles.growthSecondary}>התחלה מחדש</button>}
          </div>
        </div>
        <p className={styles.simulatedLabel}>הדגמה סימולטיבית בלבד · נתונים ולידים אינם אמיתיים</p>
      </section>

      <section className={styles.featureSection} aria-label="אפשרויות המערכת">
        <div className={styles.featureGrid}>
          <article className={styles.feature}>
            <h2 className={styles.featureTitle}>יומן וניהול תורים</h2>
            <p className={styles.featureText}>תצוגה יומית ושבועית, זמינות ותנועה פשוטה.</p>
          </article>
          <article className={styles.feature}>
            <h2 className={styles.featureTitle}>לקוחות וצמיחה</h2>
            <p className={styles.featureText}>היסטוריה, רשימת המתנה והזדמנויות לצמיחה.</p>
          </article>
          <article className={styles.feature}>
            <h2 className={styles.featureTitle}>חוויה דיגיטלית לעסק</h2>
            <p className={styles.featureText}>עמוד הזמנה מותאם לכל תחום ולכל מכשיר.</p>
          </article>
        </div>
      </section>

      <section className={styles.leadSection} aria-label="טופס תיאום הדגמה">
        <div className={styles.leadIntro}>
          <p className={styles.eyebrow}>פגישה קצרה, התאמה אמיתית</p>
          <h2>הצעד הבא של העסק שלך מתחיל כאן.</h2>
          <p>נכיר את העסק שלך ונראה לך איך MyBooking יכולה להשתלב בשגרת העבודה שלך.</p>
        </div>
        <form className={styles.leadForm} onSubmit={submitLead} noValidate>
          <input className={styles.honeypot} name="website" tabIndex={-1} autoComplete="off" value={lead.website} onChange={(event)=>setLead(current=>({...current,website:event.target.value}))} />
          <div className={styles.formGrid}>
            <label>שם מלא<input value={lead.fullName} onChange={(event)=>setLead(current=>({...current,fullName:event.target.value}))} maxLength={120} autoComplete="name" placeholder="איך לפנות אליך?" /></label>
            <label>שם העסק<input value={lead.businessName} onChange={(event)=>setLead(current=>({...current,businessName:event.target.value}))} maxLength={120} autoComplete="organization" placeholder="שם העסק" /></label>
            <label>טלפון<input value={lead.phone} onChange={(event)=>setLead(current=>({...current,phone:event.target.value}))} maxLength={20} inputMode="tel" autoComplete="tel" dir="ltr" placeholder="050-000-0000" /></label>
          </div>
          <fieldset className={styles.industryTiles}>
            <legend>תחום העסק</legend>
            {industries.map((industry)=><button key={industry.id} type="button" aria-pressed={lead.industry===industry.id} onClick={()=>setLead(current=>({...current,industry:industry.id}))}><span>{industry.english}</span><strong>{industry.name}</strong></button>)}
          </fieldset>
          <label className={styles.consent}><input type="checkbox" checked={lead.consent} onChange={(event)=>setLead(current=>({...current,consent:event.target.checked}))} /><span>אני מאשר/ת יצירת קשר לגבי הדגמת MyBooking ולקבלת מידע תפעולי. הפרטים אינם נשלחים לבד.</span></label>
          <p className={styles.privacy}>פרטיות: הפרטים נשמרים רק אם מנגנון דיורור מאובטח מוגדר במערכת. אין משלוח, CRM או הודעה אמיתית בדמו.</p>
          {leadStatus.message&&<p role={leadStatus.type==='error'?'alert':'status'} className={leadStatus.type==='error'?styles.formError:styles.formStatus}>{leadStatus.message}</p>}
          <button type="submit" disabled={leadStatus.type==='loading'} className={styles.primarySubmit}>{leadStatus.type==='loading'?'בודקים...':'בואו נתאם הדגמה אישית'}</button>
          <a className={styles.whatsappSecondary} href={salesWhatsApp} target="_blank" rel="noopener noreferrer">מעדיף לדבר איתנו ב-WhatsApp?</a>
        </form>
      </section>

      <footer className={styles.footer}>הדגמה מקומית. אין חיוב, הודעה אמיתית או קביעת תור במערכת חיצונית.</footer>
    </main>
  );
}
