import Link from 'next/link';

export default function BookingConsent({ cancellationNoticeHours }: { cancellationNoticeHours?: number | null }) {
  const hasPolicy = typeof cancellationNoticeHours === 'number' && Number.isInteger(cancellationNoticeHours)
    && cancellationNoticeHours >= 0 && cancellationNoticeHours <= 720;
  return <div className="space-y-3 text-xs leading-6 text-[#654f54]">
    {hasPolicy ? <section id="booking-cancellation-policy" aria-labelledby="booking-cancellation-title" className="rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-3">
      <h4 id="booking-cancellation-title" className="font-semibold text-[#4c2031]">מדיניות הביטולים של העסק</h4>
      <p>{cancellationNoticeHours === 0
        ? 'ניתן לבטל את התור באמצעות קישור ניהול התור עד שעת תחילתו.'
        : `ניתן לבטל את התור באמצעות קישור ניהול התור עד ${cancellationNoticeHours} שעות לפני תחילתו.`}</p>
      <p>לאחר מועד זה יש לפנות ישירות לעסק לבירור.</p>
    </section> : <p>מדיניות הביטולים אינה זמינה כרגע. לקבלת פרטים יש לפנות לבית העסק.</p>}
    <p id="booking-consent">
      בלחיצה על &quot;קביעת תור&quot; אני מאשר/ת את{' '}
      <Link href="/terms" target="_blank" rel="noopener noreferrer" className="underline">תנאי השימוש<span className="sr-only"> (נפתח בלשונית חדשה)</span></Link>,{' '}
      <Link href="/privacy" target="_blank" rel="noopener noreferrer" className="underline">מדיניות הפרטיות<span className="sr-only"> (נפתח בלשונית חדשה)</span></Link>
      {hasPolicy && <> ו<a href="#booking-cancellation-policy" className="underline">מדיניות הביטולים של העסק</a></>}.
    </p>
  </div>;
}
