'use client';
import BookingConsent from '../ui/BookingConsent';
import Image from 'next/image';
import { useEffect, useState, use } from 'react';
import { getSupabase } from '../../lib/supabase';
import davidHemoLogo from '../../logos/David Hemo.png';
import TrainerModule from '../ui/TrainerModule';
import PwaCustomerPushControls from '../ui/PwaCustomerPushControls';
import { getBusinessModule } from '../../lib/businessModules.mjs';
import { createGoogleCalendarUrl, createIcsEvent } from '../../lib/tenPhaseDomains.mjs';
import { getBrandTemplate } from '../../lib/brandTemplates.mjs';

export default function BusinessProfile({ params }) {
  const resolvedParams = use(params); const slug = resolvedParams?.slug;
  const isDemoBusiness = typeof slug === 'string' && slug.toLowerCase().trim() === 'studio-luma-demo';
  const [business, setBusiness] = useState(null); const [services, setServices] = useState([]); const [loading, setLoading] = useState(true);
  const [selectedService, setSelectedService] = useState(null); const [selectedDate, setSelectedDate] = useState('');
  const [availableSlots, setAvailableSlots] = useState([]); const [selectedTime, setSelectedTime] = useState('');
  const [customerName, setCustomerName] = useState(''); const [customerPhone, setCustomerPhone] = useState('');
  const [bookingLoading, setBookingLoading] = useState(false); const [bookingSuccess, setBookingSuccess] = useState(false);
  const [managementToken, setManagementToken] = useState(''); const [managementLinkCopied, setManagementLinkCopied] = useState(false);
  const [branding, setBranding] = useState(null);

  const [pageError, setPageError] = useState('');
  const [slotError, setSlotError] = useState('');
  const [bookingError, setBookingError] = useState('');
  const [slotsLoading, setSlotsLoading] = useState(false);
  const [demandName, setDemandName] = useState('');
  const [demandPhone, setDemandPhone] = useState('');
  const [demandStart, setDemandStart] = useState('09:00');
  const [demandEnd, setDemandEnd] = useState('18:00');
  const [demandConsent, setDemandConsent] = useState(false);
  const [demandOfferConsent, setDemandOfferConsent] = useState(false);
  const [demandPreference, setDemandPreference] = useState('whatsapp');
  const [demandMessage, setDemandMessage] = useState('');
  const [slotAttempt, setSlotAttempt] = useState(0);

  useEffect(() => {
    let active = true;
    async function load() {
      setLoading(true);
      setPageError('');
      try {
        const supabase = getSupabase();
        const normalizedSlug = slug.toLowerCase().trim();
        if (normalizedSlug === 'studio-luma-demo') {
          setBusiness({
            business_name: 'Studio Luma',
            address: null,
            city: 'Tel Aviv',
            customer_information: 'זהו עסק הדגמה. ניתן להתרשם מהשירותים ומהזמינות, אך לא ניתן לבצע הזמנות בפועל.',
            cancellation_notice_hours: 24,
            business_type: 'salon',
            slug: 'studio-luma-demo',
          });
          setServices([
            { id: 'luma-womens-cut', name: 'תספורת נשים', duration_minutes: 60, price: 180 },
            { id: 'luma-mens-cut', name: 'תספורת גברים', duration_minutes: 30, price: 90 },
            { id: 'luma-blowdry', name: 'פן ועיצוב שיער', duration_minutes: 45, price: 120 },
            { id: 'luma-roots', name: 'צבע שורשים', duration_minutes: 90, price: 260 },
            { id: 'luma-full-color', name: 'צבע מלא', duration_minutes: 120, price: 420 },
            { id: 'luma-repair', name: 'טיפול ושיקום שיער', duration_minutes: 60, price: 220 },
          ]);
          setLoading(false);
          return;
        }
        const [catalogResult, typeResult, activeResult, brandingResult] = await Promise.all([
          supabase.rpc('public_booking_catalog', { p_slug: normalizedSlug }),
          supabase.rpc('public_business_type', { p_slug: normalizedSlug }),
          supabase.rpc('public_business_is_active', { p_slug: normalizedSlug }),
          supabase.rpc('public_branding_catalog', { p_slug: normalizedSlug }),
        ]);
        if (catalogResult.error || typeResult.error || activeResult.error) throw new Error('לא ניתן לטעון את העסק. נסו לרענן את העמוד.');
        if (!active) return;
        if (activeResult.data !== true || !catalogResult.data?.length) { setBusiness(null); setServices([]); return; }
        const firstRow = catalogResult.data[0];
        const businessType = getBusinessModule(typeResult.data);
        if (!businessType) throw new Error('סוג העסק אינו מוגדר כראוי.');
        const isDemo = normalizedSlug === 'studio-luma-demo';
        setBusiness({
          business_name: isDemo ? 'Studio Luma' : firstRow.business_name,
          address: isDemo ? null : firstRow.address,
          city: isDemo ? 'Tel Aviv' : firstRow.city,
          customer_information: isDemo
            ? 'זהו עסק הדגמה. ניתן להתרשם מהשירותים ומהזמינות, אך לא ניתן לבצע הזמנות בפועל.'
            : firstRow.customer_information,
          cancellation_notice_hours: isDemo ? 24 : firstRow.cancellation_notice_hours,
          business_type: businessType,
          slug,
        });
        if (!brandingResult.error) {
          const brandingRow = Array.isArray(brandingResult.data) ? brandingResult.data[0] : brandingResult.data;
          setBranding(brandingRow || null);
        }
        setServices(catalogResult.data.filter(row => row.service_id).map(row => ({
          id: row.service_id,
          name: row.service_name,
          duration_minutes: row.duration_minutes,
          price: row.price,
        })));
      } catch (err) {
        if (active) setPageError(err instanceof Error ? err.message : 'אירעה שגיאה בטעינת העסק.');
      } finally {
        if (active) setLoading(false);
      }
    }
    if (slug) void load();
    return () => { active = false; };
  }, [slug]);

  useEffect(() => {
    if (!selectedDate || !business || !selectedService) return;
    let active = true;
    async function getSlots() {
      setSlotsLoading(true);
      setAvailableSlots([]);
      setSelectedTime('');
      setSlotError('');
      try {
        if (isDemoBusiness) {
          const date = new Date(`${selectedDate}T12:00:00Z`);
          const day = date.getUTCDay();
          if (day === 6) {
            if (active) setAvailableSlots([]);
            return;
          }
          const windows = day === 5
            ? [[9 * 60, 14 * 60]]
            : day === 0
              ? [[9 * 60, 13 * 60], [14 * 60, 18 * 60]]
              : [[9 * 60, 18 * 60]];
          const slots = [];
          const duration = selectedService.duration_minutes || 60;
          for (const [start, close] of windows) {
            for (let candidate = start; candidate + duration <= close; candidate += 30) {
              const hour = Math.floor(candidate / 60);
              const minute = candidate % 60;
              slots.push(`${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`);
            }
          }
          if (active) setAvailableSlots(slots);
          return;
        }
        const { data, error } = await getSupabase().rpc('public_available_slots_safe', {
          p_slug: business.slug,
          p_service_id: selectedService.id,
          p_local_date: selectedDate,
        });
        if (error) throw error;
        if (active) setAvailableSlots((data || []).map(slot => slot.local_label));
      } catch {
        if (active) setSlotError('לא ניתן לבדוק זמינות כרגע. נסו שוב.');
      } finally {
        if (active) setSlotsLoading(false);
      }
    }
    void getSlots();
    return () => { active = false; };
  }, [selectedDate, business, selectedService, slotAttempt, isDemoBusiness]);

  const handleDemand = async (event) => {
    event.preventDefault();
    if (!business || !selectedService || !demandConsent) {
      setDemandMessage('יש למלא פרטים ולהסכים לקבלת פנייה.');
      return;
    }
    const token = Array.from(crypto.getRandomValues(new Uint8Array(32)), byte => byte.toString(16).padStart(2, '0')).join('');
    try {
      const response = await fetch('/api/growth/demand', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({
          slug: business.slug,
          serviceId: selectedService.id,
          customerName: demandName,
          phone: demandPhone,
          preferredDates: [selectedDate].filter(Boolean),
          preferredStart: demandStart,
          preferredEnd: demandEnd,
          communicationPreference: demandPreference,
          consent: true,
          offerConsent: demandOfferConsent,
          managementToken: token,
        }),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.error || 'לא ניתן לשמור את הבקשה.');
      setDemandMessage('בקשת ההזמנה נשמרה. ניתן לבטלה דרך הקישור שנוצר עבורך.');
      setDemandName('');
      setDemandPhone('');
      setDemandConsent(false);
      setDemandOfferConsent(false);
    } catch (error) {
      setDemandMessage(error instanceof Error ? error.message : 'לא ניתן לשמור את הבקשה.');
    }
  };

  const handleBook = async (e) => {
    e.preventDefault();
    if (isDemoBusiness) {
      setBookingError('זהו עסק הדגמה. הזמנות בפועל מושבתות ואינן נשמרות.');
      return;
    }
    if (bookingLoading || slotsLoading || slotError || !business || !selectedService || !selectedDate || !selectedTime || !availableSlots.includes(selectedTime) || !customerName.trim() || !customerPhone.trim()) return;
    setBookingLoading(true);
    setBookingError('');
    try {
      const response = await fetch('/api/bookings', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({
          slug: business.slug,
          serviceId: selectedService.id,
          localDate: selectedDate,
          localStart: selectedTime,
          customerName: customerName.trim(),
          phone: customerPhone.trim(),
        }),
      });
      const result = await response.json();
      if (result.resultCode === 'SLOT_CONFLICT') {
        setSelectedTime('');
        setSlotAttempt(value => value + 1);
        setBookingError('השעה כבר נתפסה. יש לבחור שעה אחרת.');
        return;
      }
      if (!response.ok || result.resultCode !== 'BOOKED' || !result.managementToken) {
        throw new Error(result.error || 'לא ניתן להשלים את ההזמנה. נסו שוב.');
      }
      setManagementToken(result.managementToken);
      setManagementLinkCopied(false);
      setBookingSuccess(true);
    } catch {
      setBookingError('לא ניתן להשלים את ההזמנה. נסו שוב.');
    } finally {
      setBookingLoading(false);
    }
  };

  const bookingSteps = ['שירות', 'מועד', 'פרטים'];
  const activeStep = !selectedService ? 0 : !selectedTime ? 1 : 2;
  const brandTemplate = getBrandTemplate(business?.business_type, branding?.template_id);
  const brandColors = branding?.accent_color ? { ...brandTemplate?.colors, accent: branding.accent_color } : brandTemplate?.colors;
  const formatPrice = price => new Intl.NumberFormat('he-IL', {
    style: 'currency', currency: 'ILS', maximumFractionDigits: 0,
  }).format(Number(price));
  const jerusalemDateKey = date => {
    const parts = new Intl.DateTimeFormat('en-CA', {
      year: 'numeric', month: '2-digit', day: '2-digit', timeZone: 'Asia/Jerusalem',
    }).formatToParts(date).reduce((fields, part) => ({ ...fields, [part.type]: part.value }), {});
    return `${parts.year}-${parts.month}-${parts.day}`;
  };
  const addJerusalemDays = days => {
    const date = new Date(`${jerusalemDateKey(new Date())}T12:00:00Z`);
    date.setUTCDate(date.getUTCDate() + days);
    return date.toISOString().slice(0, 10);
  };
  const dateShortcuts = [
    { label: 'היום', date: addJerusalemDays(0) },
    { label: 'מחר', date: addJerusalemDays(1) },
    { label: 'בעוד יומיים', date: addJerusalemDays(2) },
  ];
  const selectedDateLabel = selectedDate
    ? new Intl.DateTimeFormat('he-IL', {
      weekday: 'long', day: 'numeric', month: 'long', timeZone: 'UTC',
    }).format(new Date(`${selectedDate}T12:00:00Z`))
    : '';

  if (loading) return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="flex min-h-svh items-center justify-center bg-[#f7f2ee] px-4 text-[#38252b]">
      <div className="flex items-center gap-3 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] px-5 py-4 text-sm text-[#806d70] shadow-[0_8px_24px_rgba(75,38,46,0.05)]">
        <span className="size-2 animate-pulse rounded-full bg-[#a87d67]" aria-hidden="true" />
        <span role="status">טוען את פרטי העסק...</span>
      </div>
    </main>
  );

  if (pageError || !business) return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="flex min-h-svh items-center justify-center bg-[#f7f2ee] px-4 py-10 text-[#38252b]">
      <section className="w-full max-w-md overflow-hidden rounded-2xl border border-[#eadbd2] bg-[#fffdfa] text-center shadow-[0_18px_46px_rgba(69,32,43,0.10)]">
        <div className="h-1 bg-gradient-to-l from-[#5a2439] via-[#ead8ca] to-[#ad8262]" />
        <div className="px-6 py-9">
          <Image src={davidHemoLogo} alt="המספרה של דוד חמו" width={76} height={76} className="mx-auto mb-5 size-[76px] rounded-full border border-[#dfcfc5] bg-white object-contain p-1" />
          <h1 className="text-xl font-semibold text-[#4c1b2b]">{pageError ? 'לא ניתן לטעון את העמוד' : 'העסק לא נמצא'}</h1>
          <p role={pageError ? 'alert' : 'status'} className="mt-2 text-sm leading-6 text-[#755f64]">
            {pageError || 'הקישור אינו זמין כרגע.'}
          </p>
        </div>
      </section>
    </main>
  );

  if (business.business_type === 'trainer') {
    return <TrainerModule business={business} services={services} />;
  }

  return (
    <main id="main-content" tabIndex={-1} dir="rtl" className="relative min-h-svh overflow-x-hidden px-4 pb-10 pt-5 sm:px-7 sm:pt-8" style={{ background: brandColors?.background || '#f7f2ee', color: brandColors?.ink || '#38252b', borderRadius: brandTemplate?.layout === 'soft' ? '24px' : undefined }}>
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-[radial-gradient(ellipse_at_5%_0%,rgba(223,197,184,0.35),transparent_34%),radial-gradient(ellipse_at_95%_75%,rgba(225,210,192,0.24),transparent_30%)]" />
      <div className="relative mx-auto max-w-[1120px]">
        {isDemoBusiness && (
          <div role="note" className="mb-5 rounded-xl border border-[#d9c9b4] bg-[#f7efe3] px-4 py-3 text-sm font-medium text-[#5f4a3d] sm:mb-6">
            <span className="ml-2 rounded-md bg-[#5a2439] px-2 py-1 text-xs font-bold text-white">DEMO</span>
            זהו עסק הדגמה. ניתן להתרשם מהשירותים ומהזמינות, אך לא ניתן לבצע הזמנות בפועל.
          </div>
        )}

        {branding?.cover_url && <div className="mb-5 h-28 overflow-hidden rounded-2xl border border-white/50 bg-cover bg-center sm:h-40" style={{ backgroundImage:`url(${branding.cover_url})` }} aria-label="תמונת כיסוי של העסק" />}
        <header className="mb-8 flex items-center gap-4 sm:mb-10">
          <div className="grid size-[68px] shrink-0 place-items-center rounded-full border border-[#dfcfc5] bg-[#fffdfb] shadow-[0_7px_20px_rgba(66,35,44,0.08)] sm:size-[80px]">
            {isDemoBusiness ? (
              <span className="grid size-[58px] place-items-center rounded-full bg-[#5a2439] text-lg font-semibold text-white sm:size-[68px]" aria-label="Studio Luma">SL</span>
            ) : branding?.logo_url ? (
              <img src={branding.logo_url} alt={business.business_name} className="size-[58px] rounded-full object-cover sm:size-[68px]" />
            ) : (
              <Image src={davidHemoLogo} alt={business.business_name} priority className="size-[58px] object-contain sm:size-[68px]" />
            )}
          </div>
          <div className="min-w-0">
            <p className="mb-1 text-[0.625rem] font-semibold tracking-[0.14em] text-[#755f64]">{['beauty','wellness'].includes(business.business_type) ? 'קביעת טיפולים' : 'קביעת תורים'}</p>
            <h1 className="truncate text-xl font-semibold text-[#512135] sm:text-[1.625rem]">{business.business_name}</h1>
            <p className="mt-1 text-xs text-[#755f64]">הזמנה ישירה מול העסק</p>
            {(branding?.instagram_url || branding?.facebook_url) && <div className="mt-2 flex gap-2" aria-label="קישורי רשתות חברתיות">{branding.instagram_url && <a href={branding.instagram_url} target="_blank" rel="noopener noreferrer" className="grid size-9 place-items-center rounded-full border bg-white text-sm font-bold" aria-label="Instagram">IG</a>}{branding.facebook_url && <a href={branding.facebook_url} target="_blank" rel="noopener noreferrer" className="grid size-9 place-items-center rounded-full border bg-white text-sm font-bold" aria-label="Facebook">FB</a>}</div>}
          </div>
        </header>

        <div className="mb-5 flex flex-wrap items-end justify-between gap-3 sm:mb-6">
          <div>
            <p className="mb-1 text-[0.625rem] font-semibold tracking-[0.14em] text-[#755f64]">הזמנה אונליין</p>
            <h2 className="text-[1.5625rem] font-semibold leading-tight text-[#4c2031] sm:text-[1.875rem]">{['beauty','wellness'].includes(business.business_type) ? 'קביעת טיפול' : 'קביעת תור'}</h2>
          </div>
          {selectedService && (
            <p className="rounded-full border border-[#e5d5cb] bg-[#fffdfa]/80 px-3 py-1.5 text-xs text-[#7e696c]">
              {selectedService.name}
            </p>
          )}
        </div>

        <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_300px] lg:gap-6">
          <section className="overflow-hidden rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 shadow-[0_12px_34px_rgba(75,38,46,0.07)]">
            <div className="border-b border-[#f0e5de] px-5 py-5 sm:px-7">
              <div className="mb-4 flex items-center justify-between gap-3">
                <div>
                  <p className="mb-1 text-[0.625rem] font-semibold tracking-[0.12em] text-[#755f64]">{`שלב ${activeStep + 1} מתוך ${bookingSteps.length}`}</p>
                  <h3 className="text-base font-semibold text-[#4c2031]">
                    {!selectedService ? (['beauty','wellness'].includes(business.business_type) ? 'בחירת טיפול' : 'בחירת שירות') : !selectedDate ? 'בחירת תאריך ושעה' : !selectedTime ? 'בחירת שעה' : 'פרטי המזמינ/ה'}
                  </h3>
                </div>
                {selectedService && (
                  <button
                    type="button"
                    onClick={() => { setSelectedService(null); setSelectedDate(''); setSelectedTime(''); setBookingError(''); }}
                    className="shrink-0 rounded-lg px-3 py-2 text-xs font-medium text-[#805d65] transition hover:bg-[#f8efea] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]"
                  >
                    חזרה לשירותים
                  </button>
                )}
              </div>
              <div aria-label="התקדמות בהזמנה" className="grid grid-cols-3 gap-2">
                {bookingSteps.map((step, index) => (
                  <div key={step} aria-current={index === activeStep ? 'step' : undefined} className={`flex items-center gap-2 border-b-2 pb-2 text-[0.6875rem] ${index <= activeStep ? 'border-[#5a2439] font-semibold text-[#5a2439]' : 'border-[#eadbd2] text-[#755f64]'}`}>
                    <span className={`grid size-5 shrink-0 place-items-center rounded-full text-[0.625rem] ${index <= activeStep ? 'bg-[#5a2439] text-white' : 'bg-[#f0e6e0] text-[#755f64]'}`}>{index + 1}</span>
                    <span>{step}</span>
                  </div>
                ))}
              </div>
            </div>

            {bookingError && <p role="alert" className="mx-5 mt-5 rounded-xl border border-[#e7c8c3] bg-[#fff5f2] px-4 py-3 text-sm text-[#843e47] sm:mx-7">{bookingError}</p>}

            {bookingSuccess ? (
              <div className="px-6 py-10 text-center sm:px-10">
                <span className="mx-auto grid size-14 place-items-center rounded-full bg-[#edf2e9] text-xl font-semibold text-[#59704c]" aria-hidden="true">✓</span>
                <h3 className="mt-4 text-xl font-semibold text-[#4c2031]">התור נקבע בהצלחה</h3>
                <p className="mt-2 text-sm text-[#806d70]">{selectedService?.name} · {selectedDate} · {selectedTime}</p>
                {selectedDate && selectedTime && (() => {
                  const start = new Date(`${selectedDate}T${selectedTime}:00+02:00`);
                  const end = new Date(start.getTime()+Number(selectedService?.duration_minutes||60)*60000);
                  const title = `${business?.business_name||'MyBooking'} · ${selectedService?.name||'תור'}`;
                  const googleUrl = createGoogleCalendarUrl({title,address:business?.address||'',start:start.toISOString(),end:end.toISOString()});
                  const ics = createIcsEvent({uid:managementToken||`booking-${selectedDate}-${selectedTime}`,title,address:business?.address||'',start:start.toISOString(),end:end.toISOString()});
                  return <div className="mt-4 flex flex-wrap justify-center gap-2">
                    <a href={googleUrl} target="_blank" rel="noreferrer" className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-3 text-xs font-bold text-[#603143]">הוספה ל־Google Calendar</a>
                    <a href={`data:text/calendar;charset=utf-8,${encodeURIComponent(ics)}`} download="mybooking-appointment.ics" className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-3 text-xs font-bold text-[#603143]">הורדת ICS</a>
                  </div>;
                })()}
                {managementToken && (
                  <div className="mt-5 rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4 text-right">
                    <p className="text-sm font-semibold text-[#4b2733]">קישור לניהול התור</p>
                    <p className="mt-1 text-xs leading-5 text-[#806d70]">שמרו את הקישור כדי לצפות בפרטי התור או לבטל לפי מדיניות העסק.</p>
                    <a href={`/manage/#${managementToken}`} dir="ltr" className="mt-3 block break-all rounded-lg bg-white px-3 py-2 text-left text-xs text-[#704454] underline decoration-[#d8c2b5] underline-offset-4">
                      {`${window.location.origin}/manage/#${managementToken}`}
                    </a>
                    <button
                      type="button"
                      onClick={async () => {
                        try {
                          await navigator.clipboard.writeText(`${window.location.origin}/manage/#${managementToken}`);
                          setManagementLinkCopied(true);
                        } catch {
                          setBookingError('לא ניתן להעתיק את הקישור.');
                        }
                      }}
                      className="mt-3 min-h-10 rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-xs font-medium text-[#603143] transition hover:bg-[#fbf5f0]"
                    >
                      {managementLinkCopied ? 'הקישור הועתק ✓' : 'העתקת קישור'}
                    </button>
                  </div>
                )}
                {managementToken&&<PwaCustomerPushControls managementToken={managementToken} compact />}
                {bookingError && <p role="alert" className="mt-3 text-xs text-[#843e47]">{bookingError}</p>}
                <button
                  type="button"
                  onClick={() => { setBookingSuccess(false); setManagementToken(''); setSelectedService(null); setSelectedDate(''); setSelectedTime(''); setBookingError(''); }}
                  className="mt-6 min-h-11 w-full rounded-xl bg-[#5a2439] px-5 py-3 text-sm font-semibold text-white shadow-[0_9px_20px_rgba(88,35,56,0.16)] transition hover:bg-[#6b2d44] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] focus-visible:ring-offset-2 sm:w-auto"
                >
                  שריון תור חדש
                </button>
              </div>
            ) : !selectedService ? (
              <div className="p-5 sm:p-7">
                {services.length === 0 ? (
                  <p className="rounded-xl border border-dashed border-[#d9c8bd] bg-[#faf6f2] px-4 py-8 text-center text-sm text-[#755f64]">לא הוגדרו שירותים להזמנה כרגע.</p>
                ) : (
                  <div className="space-y-2.5">
                    {services.map(service => (
                      <button
                        key={service.id}
                        type="button"
                        onClick={() => setSelectedService(service)}
                        className="flex min-h-[76px] w-full items-center justify-between gap-4 rounded-xl border border-[#eadbd2] bg-white px-4 py-3.5 text-right transition hover:border-[#c9a895] hover:bg-[#fffdfa] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] sm:px-5"
                      >
                        <span className="min-w-0">
                          <span className="block truncate text-sm font-semibold text-[#4b2733] sm:text-base">{service.name}</span>
                          <span className="mt-1 block text-xs text-[#755f64]">{service.duration_minutes} דקות</span>
                        </span>
                        <span className="shrink-0 text-sm font-semibold text-[#755444]">{formatPrice(service.price)}</span>
                      </button>
                    ))}
                  </div>
                )}
              </div>
            ) : (
              <form onSubmit={handleBook} className="space-y-6 p-5 sm:p-7">
                <div>
                  <label htmlFor="booking-date" className="mb-2 block text-xs font-semibold text-[#6e595d]">תאריך</label>
                  <input
                    id="booking-date"
                    type="date"
                    required
                    min={jerusalemDateKey(new Date())}
                    value={selectedDate}
                    aria-describedby="booking-date-help"
                    onChange={event => { setSelectedDate(event.target.value); setSelectedTime(''); setAvailableSlots([]); setSlotError(''); setBookingError(''); }}
                    className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]"
                  />
                  <p id="booking-date-help" className="mt-1.5 text-xs leading-5 text-[#8b777a]">ניתן לבחור תאריך או להשתמש בקיצור למטה.</p>
                  <button type="button" onClick={async()=>{
                    if(!business||!selectedService)return;
                    for(let offset=0;offset<14;offset++){
                      const date=addJerusalemDays(offset);
                      const {data,error}=await getSupabase().rpc('public_available_slots_safe',{p_slug:business.slug,p_service_id:selectedService.id,p_local_date:date});
                      if(!error&&Array.isArray(data)&&data.length>0){setSelectedDate(date);setSelectedTime('');setSlotAttempt(value=>value+1);break;}
                    }
                  }} className="mt-2.5 min-h-11 w-full rounded-xl border border-[#d6c0b4] bg-[#fffdfa] px-3 py-2 text-xs font-bold text-[#603143]">התור הקרוב ביותר</button>
                  <div className="mt-2.5 grid grid-cols-3 gap-2">
                    {dateShortcuts.map(shortcut => (
                      <button
                        key={shortcut.date}
                        type="button"
                        aria-pressed={selectedDate === shortcut.date}
                        onClick={() => { setSelectedDate(shortcut.date); setSelectedTime(''); setAvailableSlots([]); setSlotError(''); setBookingError(''); }}
                        className={`min-h-11 rounded-lg border px-2 py-2 text-xs font-medium ${selectedDate === shortcut.date ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#e5d5cb] bg-white text-[#684150] hover:bg-[#f8efea]'}`}
                      >
                        {shortcut.label}
                      </button>
                    ))}
                  </div>
                </div>

                {slotsLoading && <p role="status" className="rounded-xl bg-[#f8f0eb] px-4 py-3 text-sm text-[#806d70]">בודקים שעות פנויות...</p>}
                {slotError && (
                  <div role="alert" className="rounded-xl border border-[#e7c8c3] bg-[#fff5f2] px-4 py-3 text-sm text-[#843e47]">
                    {slotError}{' '}
                    <button type="button" onClick={() => setSlotAttempt(value => value + 1)} className="font-semibold underline underline-offset-4">נסו שוב</button>
                  </div>
                )}
                {selectedDate && !slotsLoading && !slotError && availableSlots.length === 0 && (
                  <div role="status" className="rounded-xl border border-[#eadbd2] bg-[#faf6f2] px-4 py-4">
                    <p className="text-center text-sm font-semibold text-[#755f64]">{new Date(`${selectedDate}T12:00:00Z`).getUTCDay() === 6 ? 'העסק סגור בתאריך הזה.' : 'אין שעות פנויות בתאריך הזה.'}</p>
                    <div className="mt-4 space-y-3 text-right">
                      <p className="text-xs leading-5 text-[#806d70]">אפשר להשאיר בקשה עבור מועד מתאים. הבקשה אינה קובעת תור.</p>
                      <div className="grid gap-2 sm:grid-cols-2">
                        <label className="text-xs font-semibold">שם מלא<input required maxLength={80} value={demandName} onChange={event=>setDemandName(event.target.value)} className="mt-1 w-full rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-sm" /></label>
                        <label className="text-xs font-semibold">טלפון נייד<input required dir="ltr" value={demandPhone} onChange={event=>setDemandPhone(event.target.value)} placeholder="050-0000000" className="mt-1 w-full rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-left text-sm" /></label>
                        <label className="text-xs font-semibold">טווח שעות - התחלה<input type="time" value={demandStart} onChange={event=>setDemandStart(event.target.value)} className="mt-1 w-full rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-sm" /></label>
                        <label className="text-xs font-semibold">טווח שעות - סיום<input type="time" value={demandEnd} onChange={event=>setDemandEnd(event.target.value)} className="mt-1 w-full rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-sm" /></label>
                      </div>
                      <label className="block text-xs font-semibold">עדיפות תקשורת<select value={demandPreference} onChange={event=>setDemandPreference(event.target.value)} className="mt-1 w-full rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-sm"><option value="whatsapp">WhatsApp</option><option value="phone">טלפון</option><option value="email">אימייל</option></select></label>
                      <label className="flex items-start gap-2 text-xs leading-5"><input type="checkbox" checked={demandConsent} onChange={event=>setDemandConsent(event.target.checked)} className="mt-0.5" /><span>אני מאשר/ת לעסק ליצור קשר בנושא בקשת ההזמנה. ללא קביעת תור אוטומטית.</span></label>
                      <label className="flex items-start gap-2 text-xs leading-5"><input type="checkbox" checked={demandOfferConsent} onChange={event=>setDemandOfferConsent(event.target.checked)} className="mt-0.5" /><span>אני מאשר/ת לקבל הצעות זמינות מפורשות עבור תורים מתאימים שהתפנו.</span></label>
                      {demandMessage && <p role="status" className="text-xs text-[#704454]">{demandMessage}</p>}
                      <button type="button" onClick={handleDemand} disabled={!demandConsent || isDemoBusiness} className="w-full rounded-lg bg-[#5a2439] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">שליחת בקשת הזמנה</button>
                    </div>
                  </div>
                )}
                {selectedDate && !slotsLoading && !slotError && availableSlots.length > 0 && (
                  <fieldset>
                    <legend className="mb-2.5 text-xs font-semibold text-[#6e595d]">שעה</legend>
                    <div className="grid grid-cols-3 gap-2 sm:grid-cols-4">
                      {availableSlots.map(time => (
                        <button
                          key={time}
                          type="button"
                          aria-pressed={selectedTime === time}
                          onClick={() => { setSelectedTime(time); setBookingError(''); }}
                          className={`min-h-10 rounded-lg border px-2 py-2 text-sm font-medium tabular-nums transition focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] ${selectedTime === time ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#e5d5cb] bg-white text-[#684150] hover:bg-[#f8efea]'}`}
                        >
                          {time}
                        </button>
                      ))}
                    </div>
                  </fieldset>
                )}

                {selectedTime && (
                  <div className="space-y-4 border-t border-[#f0e5de] pt-5">
                    <div>
                      <label htmlFor="customer-name" className="mb-1.5 block text-xs font-semibold text-[#6e595d]">שם מלא</label>
                      <input
                        id="customer-name"
                        type="text"
                        autoComplete="name"
                        required
                        disabled={isDemoBusiness}
                        value={customerName}
                        onChange={event => setCustomerName(event.target.value)}
                        className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]"
                        placeholder="השם שלך"
                        aria-describedby="customer-name-help"
                      />
                      <p id="customer-name-help" className="mt-1.5 text-xs text-[#8b777a]">השם שיופיע בפרטי התור.</p>
                    </div>
                    <div>
                      <label htmlFor="customer-phone" className="mb-1.5 block text-xs font-semibold text-[#6e595d]">טלפון נייד</label>
                      <input
                        id="customer-phone"
                        type="tel"
                        autoComplete="tel"
                        inputMode="tel"
                        dir="ltr"
                        required
                        disabled={isDemoBusiness}
                        value={customerPhone}
                        onChange={event => setCustomerPhone(event.target.value)}
                        className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-left text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]"
                        placeholder="050-0000000"
                        aria-describedby="customer-phone-help"
                      />
                      <p id="customer-phone-help" className="mt-1.5 text-xs text-[#8b777a]">מספר נייד ישראלי, לדוגמה 050-0000000.</p>
                    </div>
                    <section aria-label="סיכום התור לפני אישור" className="rounded-xl border border-[#eadbd2] bg-[#faf6f2] p-4">
                      <p className="text-xs font-semibold text-[#755f64]">סיכום לפני אישור</p>
                      <p className="mt-2 text-sm font-semibold text-[#4b2733]">{selectedService.name}</p>
                      <p className="mt-1 text-xs text-[#806c6e]">{selectedDateLabel} · {selectedTime} · {selectedService.duration_minutes} דקות · {formatPrice(selectedService.price)}</p>
                    </section>
                    <BookingConsent cancellationNoticeHours={business.cancellation_notice_hours} />
                    <button
                      aria-describedby="booking-consent"
                      type="submit"
                      disabled={isDemoBusiness || bookingLoading || slotsLoading}
                      className="min-h-12 w-full rounded-xl bg-[#5a2439] px-5 py-3 text-sm font-semibold text-white shadow-[0_9px_20px_rgba(88,35,56,0.16)] transition hover:bg-[#6b2d44] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-60"
                    >
                      {isDemoBusiness ? 'הזמנות מושבתות בהדגמה' : bookingLoading ? 'שומרים את התור...' : 'קביעת תור'}
                    </button>
                  </div>
                )}
              </form>
            )}
          </section>

          <aside className="space-y-4">
            {business.customer_information?.trim() && (
              <section aria-labelledby="public-customer-information-title" className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.05)]">
                <h2 id="public-customer-information-title" className="text-base font-semibold text-[#4c2031]">מידע ללקוחות</h2>
                <p dir="rtl" className="mt-3 whitespace-pre-wrap break-words text-sm leading-7 text-[#654f54]">{business.customer_information}</p>
              </section>
            )}
            <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.05)]">
              <p className="mb-2 text-[0.625rem] font-semibold tracking-[0.12em] text-[#755f64]">פרטי העסק</p>
              <h2 className="text-base font-semibold text-[#4c2031]">{business.business_name}</h2>
              {(business.address || business.city) ? (
                <a
                  href={`https://www.waze.com/ul?q=${encodeURIComponent([business.address, business.city].filter(Boolean).join(', '))}&navigate=yes`}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="mt-4 flex items-start gap-3 rounded-xl bg-[#f8f0eb] p-3 text-xs text-[#725d5e] transition hover:bg-[#f3e8e1]"
                >
                  <span className="grid size-8 shrink-0 place-items-center rounded-lg bg-white text-base text-[#704251]" aria-hidden="true">⌖</span>
                  <span className="min-w-0">
                    <span className="block font-medium">כתובת העסק</span>
                    <span className="mt-0.5 block break-words text-[#755f64]">{[business.address, business.city].filter(Boolean).join(', ')}</span>
                    <span className="mt-2 block font-medium text-[#684150] underline decoration-[#d5bcae] underline-offset-4">פתיחה ב-Waze</span>
                  </span>
                </a>
              ) : (
                <p className="mt-3 text-xs text-[#755f64]">כתובת לא זמינה</p>
              )}
            </section>

            <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.05)]">
              <p className="mb-3 text-[0.625rem] font-semibold tracking-[0.12em] text-[#755f64]">פרטי התור</p>
              {selectedService ? (
                <>
                  <h2 className="text-sm font-semibold text-[#4b2733]">{selectedService.name}</h2>
                  <div className="mt-3 space-y-2 border-t border-[#f0e5de] pt-3 text-xs text-[#806c6e]">
                    <p className="flex items-center justify-between gap-3"><span>משך</span><span className="font-medium text-[#63434b]">{selectedService.duration_minutes} דקות</span></p>
                    <p className="flex items-center justify-between gap-3"><span>מחיר</span><span className="font-semibold text-[#755444]">{formatPrice(selectedService.price)}</span></p>
                    {selectedDate && <p className="flex items-center justify-between gap-3"><span>תאריך</span><span className="text-left font-medium text-[#63434b]">{selectedDateLabel}</span></p>}
                    {selectedTime && <p className="flex items-center justify-between gap-3"><span>שעה</span><span className="font-medium tabular-nums text-[#63434b]">{selectedTime}</span></p>}
                  </div>
                </>
              ) : (
                <p className="text-xs leading-5 text-[#755f64]">{services.length ? '—' : 'אין שירותים זמינים כרגע.'}</p>
              )}
            </section>
          </aside>
        </div>
      </div>
    </main>
  );
}
