'use client';

import { useEffect, useRef, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { getSupabase } from '../../lib/supabase';
import { getBusinessModule } from '../../lib/businessModules.mjs';
import BusinessInformationForm from './BusinessInformationForm';
import TrainerModule from '../ui/TrainerModule';

const JERUSALEM_TIME_ZONE = 'Asia/Jerusalem';

function createManagementToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
}

async function hashManagementToken(token) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}

function jerusalemDateKey(value) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    year: 'numeric', month: '2-digit', day: '2-digit', timeZone: JERUSALEM_TIME_ZONE,
  }).formatToParts(value);
  const fields = Object.fromEntries(parts.map(part => [part.type, part.value]));
  return `${fields.year}-${fields.month}-${fields.day}`;
}

function shiftDateKey(dateKey, days) {
  const [year, month, day] = dateKey.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day + days, 12));
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, '0')}-${String(date.getUTCDate()).padStart(2, '0')}`;
}

function dateKeyAtNoon(dateKey) {
  return new Date(`${dateKey}T12:00:00Z`);
}

function weekStarting(dateKey) {
  const [year, month, day] = dateKey.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day, 12));
  return shiftDateKey(dateKey, -date.getUTCDay());
}

function formatJerusalemDate(dateKey, options) {
  return new Intl.DateTimeFormat('he-IL', {
    ...options,
    timeZone: 'UTC',
  }).format(dateKeyAtNoon(dateKey));
}

function formatJerusalemTime(instant) {
  return new Intl.DateTimeFormat('he-IL', {
    hour: '2-digit', minute: '2-digit', hour12: false, timeZone: JERUSALEM_TIME_ZONE,
  }).format(new Date(instant));
}

function appointmentDuration(appointment) {
  const minutes = Math.round((new Date(appointment.end_time).getTime() - new Date(appointment.start_time).getTime()) / 60000);
  return Number.isFinite(minutes) && minutes > 0 ? minutes : null;
}

function appointmentStatus(status) {
  const normalized = status === 'noshow' ? 'no_show' : status;
  const labels = {
    scheduled: 'מתוכנן',
    completed: 'הושלם',
    cancelled: 'בוטל',
    no_show: 'לא הגיע/ה',
  };
  return { label: labels[normalized] || 'סטטוס לא ידוע', className: normalized || 'unknown' };
}

export default function OwnerPanel() {
  const router = useRouter();
  const [business, setBusiness] = useState(null);
  const [appointments, setAppointments] = useState([]);
  const [services, setServices] = useState([]);
  const [customers, setCustomers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [logoutLoading, setLogoutLoading] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [selectedDate, setSelectedDate] = useState(() => jerusalemDateKey(new Date()));
  const [activeView, setActiveView] = useState('calendar');
  const [accountMenuOpen, setAccountMenuOpen] = useState(false);
  const [linkMessage, setLinkMessage] = useState('');
  const [customerManagementLink, setCustomerManagementLink] = useState('');
  const [managementLinkCopied, setManagementLinkCopied] = useState(false);
  const [cancellationNoticeHours, setCancellationNoticeHours] = useState('24');
  const [cancellationSettingsSaving, setCancellationSettingsSaving] = useState(false);
  const [cancellationSettingsMessage, setCancellationSettingsMessage] = useState('');
  const [editingServiceId, setEditingServiceId] = useState(null);
  const [serviceForm, setServiceForm] = useState({ name: '', duration: '30', price: '' });
  const [serviceSaving, setServiceSaving] = useState(false);
  const [serviceMessage, setServiceMessage] = useState('');
  const serviceFormRef = useRef(null);
  const serviceNameInputRef = useRef(null);
  const [customerSearch, setCustomerSearch] = useState('');
  const [customerDetailKey, setCustomerDetailKey] = useState(null);
  const [bookingOpen, setBookingOpen] = useState(false);
  const [bookingStep, setBookingStep] = useState('customer');
  const [bookingCustomerMode, setBookingCustomerMode] = useState('existing');
  const [bookingCustomerKey, setBookingCustomerKey] = useState(null);
  const [bookingCustomerSearch, setBookingCustomerSearch] = useState('');
  const [bookingNewName, setBookingNewName] = useState('');
  const [bookingNewPhone, setBookingNewPhone] = useState('');
  const [bookingServiceId, setBookingServiceId] = useState(null);
  const [bookingDate, setBookingDate] = useState('');
  const [bookingTime, setBookingTime] = useState('');
  const [bookingSlots, setBookingSlots] = useState([]);
  const [bookingSlotsLoading, setBookingSlotsLoading] = useState(false);
  const [bookingSlotsError, setBookingSlotsError] = useState('');
  const [bookingSlotAttempt, setBookingSlotAttempt] = useState(0);
  const [bookingSaving, setBookingSaving] = useState(false);
  const [bookingMessage, setBookingMessage] = useState('');
  const [appointmentActionMessage, setAppointmentActionMessage] = useState(null);
  const [appointmentSavingId, setAppointmentSavingId] = useState(null);
  const [reschedulingAppointmentId, setReschedulingAppointmentId] = useState(null);
  const [rescheduleDate, setRescheduleDate] = useState('');
  const [rescheduleServiceId, setRescheduleServiceId] = useState(null);
  const [rescheduleTime, setRescheduleTime] = useState('');
  const [rescheduleSlots, setRescheduleSlots] = useState([]);
  const [rescheduleSlotsLoading, setRescheduleSlotsLoading] = useState(false);
  const [rescheduleSlotsError, setRescheduleSlotsError] = useState('');
  const [rescheduleSlotAttempt, setRescheduleSlotAttempt] = useState(0);
  const [rescheduleSaving, setRescheduleSaving] = useState(false);

  useEffect(() => {
    let active = true;
    let request = 0;
    let ownerId = null;
    let subscription;
    let refreshTimer;

    function clearData() {
      setBusiness(null);
      setAppointments([]);
      setServices([]);
      setCustomers([]);
    }

    async function load() {
      const current = ++request;
      const isCurrent = () => active && current === request;
      setLoading(true);
      setError('');
      clearData();
      try {
        const supabase = getSupabase();
        // Validate identity with Auth; never take the business ID from the URL.
        const { data: { user }, error: authError } = await supabase.auth.getUser();
        if (!isCurrent()) return;
        if (authError || !user) {
          if (!user && (!authError || authError.name === 'AuthSessionMissingError')) {
            router.replace('/');
            return;
          }
          throw new Error('לא ניתן לאמת את ההתחברות. נסו שוב או התחברו מחדש.');
        }
        ownerId = user.id;
        const { data: profile, error: profileError } = await supabase
          .from('profiles').select('id, business_name, slug, address, city, customer_information, weekly_hours, cancellation_notice_hours, business_type')
          .eq('id', user.id).maybeSingle();
        if (!isCurrent()) return;
        if (profileError) throw new Error('לא ניתן לטעון את פרטי העסק. נסו שוב.');
        if (!profile) throw new Error('לא נמצא עסק המקושר לחשבון זה. יש לפנות לתמיכה.');
        if (profile.id !== user.id) throw new Error('אין הרשאה לצפות בעסק זה.');
        const businessType = getBusinessModule(profile.business_type);
        if (!businessType) throw new Error('סוג העסק אינו מוגדר כראוי.');

        if (businessType === 'trainer') {
          const { data: moduleServices, error: moduleServicesError } = await supabase
            .from('services')
            .select('id, profile_id, name, duration_minutes, price, is_active')
            .eq('profile_id', user.id)
            .order('name');
          if (!isCurrent()) return;
          if (moduleServicesError) throw new Error('לא ניתן לטעון את שירותי העסק. נסו שוב.');
          if ((moduleServices || []).some(row => row.profile_id !== user.id)) {
            throw new Error('אין הרשאה לצפות בשירותי העסק.');
          }
          setBusiness(profile);
          setServices(moduleServices || []);
          return;
        }

        // These filters scope the UI. Supabase RLS must also enforce ownership.
        const [appointmentResult, serviceResult, customerResult] = await Promise.all([
          supabase.from('appointments')
            .select('id, profile_id, service_id, customer_id, customer_name, customer_phone, start_time, end_time, status, cancelled_at, cancelled_by, cancellation_reason')
            .eq('profile_id', user.id).order('start_time', { ascending: true }),
          supabase.from('services')
            .select('id, profile_id, name, duration_minutes, price, is_active')
            .eq('profile_id', user.id).order('name'),
          supabase.from('customers')
            .select('id, profile_id, name, normalized_phone, created_at')
            .eq('profile_id', user.id).order('name'),
        ]);
        if (!isCurrent()) return;
        if (appointmentResult.error || serviceResult.error || customerResult.error) {
          throw new Error('לא ניתן לטעון את התורים והשירותים. נסו שוב.');
        }
        const ownAppointments = appointmentResult.data || [];
        const ownServices = serviceResult.data || [];
        const ownCustomers = customerResult.data || [];
        if ([...ownAppointments, ...ownServices, ...ownCustomers].some(row => row.profile_id !== user.id)) {
          throw new Error('אין הרשאה לצפות בנתונים אלה.');
        }
        setBusiness(profile);
        setCancellationNoticeHours(String(profile.cancellation_notice_hours ?? 24));
        setAppointments(ownAppointments);
        setServices(ownServices);
        setCustomers(ownCustomers);
      } catch (err) {
        if (isCurrent()) setError(err instanceof Error ? err.message : 'אירעה שגיאה בטעינת העסק.');
      } finally {
        if (isCurrent()) setLoading(false);
      }
    }

    try {
      const supabase = getSupabase();
      subscription = supabase.auth.onAuthStateChange((event, session) => {
        if (!active) return;
        if (event === 'SIGNED_OUT' || (event !== 'INITIAL_SESSION' && !session)) {
          ++request;
          ownerId = null;
          clearData();
          setLoading(false);
          router.replace('/');
        } else if (event === 'SIGNED_IN' && session.user.id !== ownerId) {
          ++request;
          ownerId = null;
          clearData();
          setLoading(true);
          // Run outside the auth callback to avoid holding the SDK auth lock.
          refreshTimer = setTimeout(() => { if (active) void load(); }, 0);
        }
      }).data.subscription;
    } catch {
      // load() reports configuration failures through the normal error state.
    }
    void load();
    return () => {
      active = false;
      ++request;
      clearTimeout(refreshTimer);
      subscription?.unsubscribe();
    };
  }, [router, attempt]);

  useEffect(() => {
    if (!bookingOpen || !business?.slug || !bookingDate || !bookingServiceId) return;
    let active = true;
    async function loadSlots() {
      setBookingSlotsLoading(true);
      setBookingSlots([]);
      setBookingSlotsError('');
      try {
        const { data, error: slotsError } = await getSupabase().rpc('public_available_slots', {
          p_slug: business.slug,
          p_service_id: bookingServiceId,
          p_local_date: bookingDate,
        });
        if (slotsError) throw slotsError;
        if (active) setBookingSlots(data || []);
      } catch {
        if (active) setBookingSlotsError('לא ניתן לבדוק זמינות כרגע. נסו שוב.');
      } finally {
        if (active) setBookingSlotsLoading(false);
      }
    }
    void loadSlots();
    return () => { active = false; };
  }, [bookingOpen, bookingDate, bookingServiceId, bookingSlotAttempt, business?.slug]);

  useEffect(() => {
    if (!reschedulingAppointmentId || !business?.slug || !rescheduleDate || !rescheduleServiceId) return;
    let active = true;
    async function loadSlots() {
      setRescheduleSlotsLoading(true);
      setRescheduleSlots([]);
      setRescheduleSlotsError('');
      try {
        const { data, error: slotsError } = await getSupabase().rpc('public_available_slots', {
          p_slug: business.slug,
          p_service_id: rescheduleServiceId,
          p_local_date: rescheduleDate,
        });
        if (slotsError) throw slotsError;
        if (active) setRescheduleSlots(data || []);
      } catch {
        if (active) setRescheduleSlotsError('לא ניתן לבדוק זמינות כרגע. נסו שוב.');
      } finally {
        if (active) setRescheduleSlotsLoading(false);
      }
    }
    void loadSlots();
    return () => { active = false; };
  }, [reschedulingAppointmentId, rescheduleDate, rescheduleServiceId, rescheduleSlotAttempt, business?.slug]);

  const todayDate = jerusalemDateKey(new Date());
  const weekStart = weekStarting(selectedDate);
  const weekDays = Array.from({ length: 7 }, (_, index) => shiftDateKey(weekStart, index));
  const selectedAppointments = appointments.filter(appointment =>
    jerusalemDateKey(new Date(appointment.start_time)) === selectedDate
  );
  const todayAppointments = appointments.filter(appointment =>
    jerusalemDateKey(new Date(appointment.start_time)) === todayDate && appointment.status !== 'cancelled'
  );
  const serviceById = new Map(services.map(service => [service.id, service]));
  const activeServices = services.filter(service => service.is_active);
  const appointmentsByCustomerId = appointments.reduce((groups, appointment) => {
    if (!appointment.customer_id) return groups;
    const history = groups.get(appointment.customer_id) || [];
    history.push(appointment);
    groups.set(appointment.customer_id, history);
    return groups;
  }, new Map());
  const customerSummaries = customers.map(customer => {
    const customerAppointments = appointmentsByCustomerId.get(customer.id) || [];
    const serviceCounts = new Map();
    const serviceNames = new Set();
    for (const appointment of customerAppointments) {
      const serviceName = serviceById.get(appointment.service_id)?.name;
      if (!serviceName) continue;
      serviceNames.add(serviceName);
      serviceCounts.set(serviceName, (serviceCounts.get(serviceName) || 0) + 1);
    }
    const lastAppointment = customerAppointments.reduce((latest, appointment) =>
      !latest || new Date(appointment.start_time) > new Date(latest) ? appointment.start_time : latest,
    null);
    return {
      key: `customer:${customer.id}`,
      id: customer.id,
      name: customer.name,
      phone: customer.normalized_phone,
      visits: customerAppointments.length,
      lastAppointment: lastAppointment || customer.created_at,
      services: Array.from(serviceNames),
      usualService: Array.from(serviceCounts.entries()).sort((a, b) => b[1] - a[1])[0]?.[0] || null,
      appointments: customerAppointments.slice().sort((a, b) => new Date(b.start_time) - new Date(a.start_time)),
      completed: customerAppointments.filter(appointment => appointment.status === 'completed').length,
      cancelled: customerAppointments.filter(appointment => appointment.status === 'cancelled').length,
      noShow: customerAppointments.filter(appointment => appointment.status === 'no_show' || appointment.status === 'noshow').length,
    };
  }).sort((a, b) => new Date(b.lastAppointment) - new Date(a.lastAppointment));
  const normalizedCustomerSearch = customerSearch.trim().toLowerCase();
  const filteredCustomerSummaries = normalizedCustomerSearch
    ? customerSummaries.filter(customer =>
        customer.name.toLowerCase().includes(normalizedCustomerSearch) ||
        customer.phone.toLowerCase().includes(normalizedCustomerSearch)
      )
    : customerSummaries;
  const selectedCustomer = customerDetailKey ? customerSummaries.find(customer => customer.key === customerDetailKey) || null : null;
  const normalizedBookingCustomerSearch = bookingCustomerSearch.trim().toLowerCase();
  const bookingCustomerOptions = normalizedBookingCustomerSearch
    ? customerSummaries.filter(customer =>
        customer.name.toLowerCase().includes(normalizedBookingCustomerSearch) ||
        customer.phone.toLowerCase().includes(normalizedBookingCustomerSearch)
      )
    : customerSummaries;
  const bookingSelectedCustomer = bookingCustomerKey ? customerSummaries.find(customer => customer.key === bookingCustomerKey) || null : null;
  const bookingSelectedService = bookingServiceId ? serviceById.get(bookingServiceId) || null : null;
  const bookingCustomerReady = bookingCustomerMode === 'existing'
    ? Boolean(bookingSelectedCustomer)
    : Boolean(bookingNewName.trim() && /^\+9725[0-9]{8}$/.test(bookingNewPhone.trim()));
  const bookingCustomerName = bookingCustomerMode === 'existing' ? bookingSelectedCustomer?.name : bookingNewName.trim();
  const bookingCustomerPhone = bookingCustomerMode === 'existing' ? bookingSelectedCustomer?.phone : bookingNewPhone.trim();
  const todayPriceListValue = todayAppointments.reduce((total, appointment) => {
    if (!['scheduled', 'completed'].includes(appointment.status)) return total;
    const price = Number(serviceById.get(appointment.service_id)?.price);
    return Number.isFinite(price) && price >= 0 ? total + price : total;
  }, 0);
  const todayBookedMinutes = todayAppointments.reduce((total, appointment) =>
    total + (appointmentDuration(appointment) || 0), 0
  );
  const selectedDateLabel = formatJerusalemDate(selectedDate, {
    weekday: 'long', day: 'numeric', month: 'long', year: 'numeric',
  });

  function publicBookingUrl() {
    if (!business?.slug || typeof window === 'undefined') return '';
    return `${window.location.origin}/${encodeURIComponent(business.slug)}`;
  }

  async function copyBookingLink() {
    const url = publicBookingUrl();
    if (!url) return;
    try {
      await navigator.clipboard.writeText(url);
      setLinkMessage('הקישור הועתק');
    } catch {
      setLinkMessage('לא ניתן להעתיק כרגע');
    }
  }

  async function shareBookingLink() {
    const url = publicBookingUrl();
    if (!url) return;
    if (navigator.share) {
      try {
        await navigator.share({ title: business.business_name, url });
        setLinkMessage('הקישור שותף');
      } catch (shareError) {
        if (shareError instanceof Error && shareError.name === 'AbortError') return;
        setLinkMessage('לא ניתן לשתף כרגע');
      }
      return;
    }
    await copyBookingLink();
  }

  async function copyCustomerManagementLink() {
    if (!customerManagementLink) return;
    try {
      await navigator.clipboard.writeText(customerManagementLink);
      setManagementLinkCopied(true);
    } catch {
      setBookingMessage('לא ניתן להעתיק את קישור הניהול כרגע.');
    }
  }

  function resetBookingWizard() {
    setBookingStep('customer');
    setBookingCustomerMode('existing');
    setBookingCustomerKey(null);
    setBookingCustomerSearch('');
    setBookingNewName('');
    setBookingNewPhone('');
    setBookingServiceId(null);
    setBookingDate('');
    setBookingTime('');
  }

  function openBookingModal(prefillCustomerKey = null) {
    resetBookingWizard();
    setBookingMessage('');
    setCustomerManagementLink('');
    setManagementLinkCopied(false);
    if (prefillCustomerKey) {
      setBookingCustomerMode('existing');
      setBookingCustomerKey(prefillCustomerKey);
      setBookingStep('service');
    }
    setBookingOpen(true);
  }

  function closeBookingModal() {
    setBookingOpen(false);
    resetBookingWizard();
  }

  async function submitOwnerBooking() {
    if (!business || !bookingSelectedService || !bookingDate || !bookingTime || !bookingCustomerReady || bookingSaving) return;
    setBookingSaving(true);
    setBookingMessage('');
    try {
      const managementToken = createManagementToken();
      const { data: resultCode, error: bookingError } = await getSupabase().rpc('owner_create_appointment', {
        p_service_id: bookingSelectedService.id,
        p_local_date: bookingDate,
        p_local_start: bookingTime,
        p_customer_name: bookingCustomerName,
        p_normalized_phone: bookingCustomerPhone,
        p_cancellation_token_hash: await hashManagementToken(managementToken),
      });
      if (bookingError) throw bookingError;
      if (resultCode !== 'BOOKED') {
        const resultMessages = {
          SLOT_CONFLICT: 'השעה כבר נתפסה. יש לבחור שעה אחרת.',
          BUSINESS_TYPE_UNSUPPORTED: 'מודול ההזמנות הזה עדיין אינו זמין לסוג העסק.',
          PAST_APPOINTMENT: 'אי אפשר לקבוע תור במועד שכבר עבר.',
          SERVICE_INACTIVE: 'השירות אינו זמין להזמנה.',
          INVALID_PHONE: 'יש להזין מספר נייד בפורמט ‎+9725XXXXXXXX.',
          INVALID_START: 'המועד שנבחר אינו זמין.',
          OUTSIDE_HOURS: 'המועד שנבחר מחוץ לשעות הפעילות.',
          OFF_GRID: 'המועד שנבחר אינו תואם את מרווחי התורים.',
          UNAUTHORIZED: 'אין הרשאה לקבוע תור עבור העסק הזה.',
        };
        setBookingMessage(resultMessages[resultCode] || 'לא ניתן לקבוע את התור כרגע. נסו שוב.');
        if (resultCode === 'SLOT_CONFLICT') {
          setBookingTime('');
          setBookingSlotAttempt(value => value + 1);
          setBookingStep('datetime');
        }
        return;
      }
      closeBookingModal();
      setBookingMessage('התור נקבע בהצלחה.');
      setCustomerManagementLink(`${window.location.origin}/manage/#${managementToken}`);
      setManagementLinkCopied(false);
      setAttempt(value => value + 1);
    } catch {
      setBookingMessage('לא ניתן לקבוע את התור כרגע. נסו שוב.');
    } finally {
      setBookingSaving(false);
    }
  }

  async function transitionAppointment(appointmentId, nextStatus) {
    setAppointmentActionMessage(null);
    setAppointmentSavingId(appointmentId);
    try {
      const { data: resultCode, error: transitionError } = await getSupabase().rpc('owner_transition_appointment', {
        p_appointment_id: appointmentId,
        p_to_status: nextStatus,
      });
      if (transitionError) throw transitionError;
      if (resultCode !== 'UPDATED') {
        setAppointmentActionMessage({
          appointmentId,
          text: resultCode === 'INVALID_STATUS_TRANSITION'
            ? 'אפשר לעדכן רק תור מתוכנן.'
            : 'לא ניתן לעדכן את התור. נסו שוב.',
        });
        return;
      }
      setAppointments(current => current.map(appointment =>
        appointment.id === appointmentId ? { ...appointment, status: nextStatus } : appointment
      ));
    } catch {
      setAppointmentActionMessage({ appointmentId, text: 'לא ניתן לעדכן את התור כרגע. נסו שוב.' });
    } finally {
      setAppointmentSavingId(null);
    }
  }

  function beginReschedule(appointment) {
    setAppointmentActionMessage(null);
    setReschedulingAppointmentId(appointment.id);
    setRescheduleDate(jerusalemDateKey(new Date(appointment.start_time)));
    setRescheduleServiceId(serviceById.get(appointment.service_id)?.is_active
      ? appointment.service_id
      : activeServices[0]?.id || null);
    setRescheduleTime('');
  }

  function cancelReschedule() {
    setReschedulingAppointmentId(null);
    setRescheduleDate('');
    setRescheduleServiceId(null);
    setRescheduleTime('');
    setRescheduleSlots([]);
    setRescheduleSlotsError('');
  }

  async function saveReschedule(event) {
    event.preventDefault();
    if (!reschedulingAppointmentId || !rescheduleServiceId || !rescheduleDate || !rescheduleTime || rescheduleSaving) return;
    setRescheduleSaving(true);
    setAppointmentActionMessage(null);
    try {
      const { data: resultCode, error: rescheduleError } = await getSupabase().rpc('owner_reschedule_appointment', {
        p_appointment_id: reschedulingAppointmentId,
        p_service_id: rescheduleServiceId,
        p_local_date: rescheduleDate,
        p_local_start: rescheduleTime,
      });
      if (rescheduleError) throw rescheduleError;
      if (resultCode !== 'RESCHEDULED') {
        setAppointmentActionMessage({
          appointmentId: reschedulingAppointmentId,
          text: resultCode === 'SLOT_CONFLICT'
            ? 'המועד כבר אינו פנוי. יש לבחור שעה אחרת.'
            : 'לא ניתן לשנות את מועד התור. בדקו את הפרטים ונסו שוב.',
        });
        if (resultCode === 'SLOT_CONFLICT') {
          setRescheduleTime('');
          setRescheduleSlotAttempt(value => value + 1);
        }
        return;
      }
      cancelReschedule();
      setAttempt(value => value + 1);
    } catch {
      setAppointmentActionMessage({ appointmentId: reschedulingAppointmentId, text: 'לא ניתן לשנות את מועד התור כרגע. נסו שוב.' });
    } finally {
      setRescheduleSaving(false);
    }
  }

  const bookingSteps = [
    { id: 'customer', label: 'לקוח' },
    { id: 'service', label: 'שירות' },
    { id: 'datetime', label: 'תאריך ושעה' },
    { id: 'confirm', label: 'אישור' },
  ];

  function goBookingNext() {
    const index = bookingSteps.findIndex(step => step.id === bookingStep);
    if (index < bookingSteps.length - 1) setBookingStep(bookingSteps[index + 1].id);
  }

  function goBookingBack() {
    const index = bookingSteps.findIndex(step => step.id === bookingStep);
    if (index > 0) setBookingStep(bookingSteps[index - 1].id);
  }

  function resetServiceForm() {
    setEditingServiceId(null);
    setServiceForm({ name: '', duration: '30', price: '' });
    setServiceMessage('');
  }

  function openNewServiceForm() {
    resetServiceForm();
    serviceFormRef.current?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    serviceNameInputRef.current?.focus();
  }

  function editService(service) {
    setEditingServiceId(service.id);
    setServiceForm({
      name: service.name || '',
      duration: String(service.duration_minutes ?? 30),
      price: String(service.price ?? ''),
    });
    setServiceMessage('');
  }

  async function saveService(event) {
    event.preventDefault();
    if (!business || serviceSaving) return;

    const name = serviceForm.name.trim();
    const duration = Number(serviceForm.duration);
    const price = Number(serviceForm.price);
    if (!name || !Number.isInteger(duration) || duration <= 0 || !Number.isFinite(price) || price < 0) {
      setServiceMessage('בדקו את שם השירות, משך הטיפול והמחיר.');
      return;
    }

    setServiceSaving(true);
    setServiceMessage('');
    try {
      const supabase = getSupabase();
      const values = { name, duration_minutes: duration, price };
      if (editingServiceId) {
        const { data, error: updateError } = await supabase
          .from('services')
          .update(values)
          .eq('id', editingServiceId)
          .eq('profile_id', business.id)
          .select('id, profile_id, name, duration_minutes, price, is_active')
          .single();
        if (updateError) throw updateError;
        if (!data || data.profile_id !== business.id) throw new Error('לא ניתן לעדכן את השירות.');
        setServices(current => current.map(service => service.id === data.id ? data : service).sort((a, b) => a.name.localeCompare(b.name, 'he')));
        setServiceMessage('השירות עודכן.');
      } else {
        const { data, error: insertError } = await supabase
          .from('services')
          .insert({ profile_id: business.id, ...values })
          .select('id, profile_id, name, duration_minutes, price, is_active')
          .single();
        if (insertError) throw insertError;
        if (!data || data.profile_id !== business.id) throw new Error('לא ניתן להוסיף את השירות.');
        setServices(current => [...current, data].sort((a, b) => a.name.localeCompare(b.name, 'he')));
        setServiceMessage('השירות נוסף.');
      }
      setEditingServiceId(null);
      setServiceForm({ name: '', duration: '30', price: '' });
    } catch {
      setServiceMessage('לא ניתן לשמור את השירות כרגע. בדקו הרשאות ונסו שוב.');
    } finally {
      setServiceSaving(false);
    }
  }

  async function saveCancellationNotice(event) {
    event.preventDefault();
    if (!business || cancellationSettingsSaving) return;
    const hours = Number(cancellationNoticeHours);
    if (!Number.isInteger(hours) || hours < 0 || hours > 720) {
      setCancellationSettingsMessage('יש לבחור מספר שלם בין 0 ל־720 שעות.');
      return;
    }
    setCancellationSettingsSaving(true);
    setCancellationSettingsMessage('');
    try {
      const { data, error: updateError } = await getSupabase()
        .from('profiles')
        .update({ cancellation_notice_hours: hours })
        .eq('id', business.id)
        .select('id, cancellation_notice_hours')
        .single();
      if (updateError) throw updateError;
      if (data?.id !== business.id) throw new Error('Profile update did not return the owner row.');
      setBusiness(current => ({ ...current, cancellation_notice_hours: data.cancellation_notice_hours }));
      setCancellationSettingsMessage('מדיניות הביטול נשמרה.');
    } catch {
      setCancellationSettingsMessage('לא ניתן לשמור את מדיניות הביטול כרגע. בדקו הרשאות ונסו שוב.');
    } finally {
      setCancellationSettingsSaving(false);
    }
  }

  async function toggleServiceActive(service) {
    if (!business || serviceSaving) return;
    setServiceSaving(true);
    setServiceMessage('');
    try {
      const { data, error: updateError } = await getSupabase()
        .from('services')
        .update({ is_active: !service.is_active })
        .eq('id', service.id)
        .eq('profile_id', business.id)
        .select('id, profile_id, name, duration_minutes, price, is_active')
        .single();
      if (updateError) throw updateError;
      if (!data || data.profile_id !== business.id) throw new Error('לא ניתן לעדכן את השירות.');
      setServices(current => current.map(item => item.id === data.id ? data : item));
      if (!data.is_active && bookingServiceId === data.id) {
        setBookingServiceId(null);
        setBookingTime('');
      }
      setServiceMessage(data.is_active ? 'השירות חזר להיות זמין להזמנה.' : 'השירות הוסר זמנית מההזמנות.');
    } catch {
      setServiceMessage('לא ניתן לעדכן את זמינות השירות כרגע. נסו שוב.');
    } finally {
      setServiceSaving(false);
    }
  }

  async function logout() {
    setLogoutLoading(true);
    setError('');
    try {
      const { error: logoutError } = await getSupabase().auth.signOut();
      if (logoutError) throw logoutError;
      setBusiness(null);
      setAppointments([]);
      setServices([]);
      router.replace('/');
    } catch {
      setError('ההתנתקות נכשלה. נסו שוב.');
    } finally {
      setLogoutLoading(false);
    }
  }

  const navigation = [
    { id: 'calendar', label: 'יומן', glyph: '▦' },
    { id: 'customers', label: 'לקוחות', glyph: '◉' },
    { id: 'smart-fill', label: 'Smart Fill', glyph: '✦' },
    { id: 'services', label: 'שירותים', glyph: '◷' },
    { id: 'business', label: 'העסק שלי', glyph: '⌂' },
  ];
  const greetingHour = Number(new Intl.DateTimeFormat('en-GB', {
    hour: '2-digit', hour12: false, timeZone: JERUSALEM_TIME_ZONE,
  }).format(new Date()));
  const greeting = greetingHour < 12 ? 'בוקר טוב' : greetingHour < 17 ? 'צהריים טובים' : 'ערב טוב';
  const formatCurrency = value => new Intl.NumberFormat('he-IL', {
    style: 'currency', currency: 'ILS', maximumFractionDigits: 0,
  }).format(value);

  const navigationItems = (mobile = false) => navigation.map(item => (
    <button
      key={item.id}
      type="button"
      aria-current={activeView === item.id ? 'page' : undefined}
      onClick={() => {
        setActiveView(item.id);
        if (item.id === 'customers') setCustomerDetailKey(null);
      }}
      className={`${mobile ? 'min-w-0 flex-1 flex-col gap-1 py-2' : 'w-full gap-3 px-3 py-3'} flex items-center rounded-xl text-right transition ${activeView === item.id ? 'bg-[#f5ebe5] font-semibold text-[#5c2034]' : 'text-[#856f72] hover:bg-[#faf5f1]'} ${mobile && activeView === item.id ? 'font-semibold' : ''}`}
    >
      <span className={`${mobile ? 'text-lg' : 'grid size-8 place-items-center rounded-lg bg-white/70 text-lg'} leading-none`} aria-hidden="true">{item.glyph}</span>
      <span className={mobile ? 'text-[10px]' : 'text-sm'}>{item.label}</span>
    </button>
  ));

  const bookingLinkCard = business && (
    <section className="rounded-2xl border border-[#e8d8ce] bg-[#fffdfa] p-4 shadow-[0_8px_24px_rgba(75,38,46,0.06)]">
      <div className="mb-3 flex items-center gap-2">
        <span className="grid size-8 place-items-center rounded-lg bg-[#f4e9e2] text-[#6e3746]" aria-hidden="true">↗</span>
        <div>
          <h2 className="text-sm font-semibold text-[#47232d]">הקישור שלי להזמנת תורים</h2>
          <p className="text-[11px] text-[#8d7775]">העמוד הציבורי של העסק</p>
        </div>
      </div>
      <Link
        href={`/${encodeURIComponent(business.slug)}`}
        target="_blank"
        rel="noopener noreferrer"
        dir="ltr"
        className="block truncate rounded-lg bg-[#f8f3ef] px-3 py-2 text-left text-xs text-[#704a4a] underline decoration-[#d8c2b5] underline-offset-4"
      >
        /{business.slug}
      </Link>
      <div className="mt-3 grid grid-cols-2 gap-2">
        <button type="button" onClick={copyBookingLink} className="rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-xs font-medium text-[#603143] transition hover:bg-[#fbf5f0] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]">
          {linkMessage === 'הקישור הועתק' ? 'הועתק ✓' : 'העתקה'}
        </button>
        <button type="button" onClick={shareBookingLink} className="rounded-lg bg-[#f2e6df] px-3 py-2 text-xs font-medium text-[#603143] transition hover:bg-[#ead8ce] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]">
          שיתוף
        </button>
      </div>
      {linkMessage && <p role="status" className="mt-2 text-[11px] text-[#7b6467]">{linkMessage}</p>}
    </section>
  );

  if (business && getBusinessModule(business.business_type) === 'trainer') {
    return <TrainerModule business={business} services={services} mode="owner" onLogout={logout} />;
  }

  return (
    <main dir="rtl" className="relative min-h-svh overflow-x-hidden bg-[#f7f2ee] pb-24 text-[#38252b] lg:pb-10">
      <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-[radial-gradient(ellipse_at_5%_0%,rgba(223,197,184,0.35),transparent_34%),radial-gradient(ellipse_at_95%_75%,rgba(225,210,192,0.24),transparent_30%)]" />
      <div className="relative mx-auto max-w-[1440px] px-4 pb-8 pt-5 sm:px-7 sm:pt-8 lg:px-10 lg:pt-10">
        <header className="mb-7 flex items-center justify-between gap-4 sm:mb-9">
          <div className="flex min-w-0 items-center gap-3 sm:gap-4">
            <div className="grid size-12 shrink-0 place-items-center rounded-full border border-[#dfcfc5] bg-[#fffdfb] shadow-[0_7px_20px_rgba(66,35,44,0.08)] sm:size-14">
              <Image src="/logo.png" alt="LUMIERA" width={44} height={44} priority className="size-10 rounded-full object-contain sm:size-12" />
            </div>
            <div className="min-w-0">
              <p className="mb-1 text-[9px] font-semibold tracking-[0.18em] text-[#987f70] sm:text-[10px]" dir="ltr">LUMIERA · BUSINESS STUDIO</p>
              <h1 className="truncate text-lg font-semibold text-[#512135] sm:text-[22px]">{business?.business_name || 'ניהול העסק'}</h1>
              <p className="mt-0.5 hidden text-xs text-[#877477] sm:block">{greeting}, זה היומן שלך</p>
            </div>
          </div>

          <div className="flex shrink-0 items-center gap-3">
            <p className="hidden text-left text-xs text-[#7e6b6d] md:block">
              {formatJerusalemDate(todayDate, { weekday: 'long', day: 'numeric', month: 'long' })}
            </p>
            <div className="relative">
              <button
                type="button"
                aria-label="חשבון והגדרות"
                aria-expanded={accountMenuOpen}
                onClick={() => setAccountMenuOpen(open => !open)}
                className="grid size-10 place-items-center rounded-full border border-[#dfcfc5] bg-[#fffdfa] text-sm font-semibold text-[#6c3b49] shadow-sm transition hover:border-[#b99282] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]"
              >
                {(business?.business_name || 'L').trim().slice(0, 1)}
              </button>
              {accountMenuOpen && (
                <div className="absolute left-0 top-12 z-30 w-52 rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-2 shadow-[0_14px_34px_rgba(57,31,39,0.15)]">
                  <p className="truncate px-3 py-2 text-xs font-medium text-[#6b555a]">{business?.business_name}</p>
                  <Link href={`/${encodeURIComponent(business?.slug || '')}`} target="_blank" rel="noopener noreferrer" className="block rounded-lg px-3 py-2 text-xs text-[#725c60] hover:bg-[#f7efea]">
                    לעמוד ההזמנות
                  </Link>
                  <button type="button" onClick={logout} disabled={logoutLoading} className="w-full rounded-lg px-3 py-2 text-right text-xs text-[#8b5960] hover:bg-[#fbf0ed] disabled:opacity-50">
                    {logoutLoading ? 'מתנתק...' : 'התנתקות'}
                  </button>
                </div>
              )}
            </div>
          </div>
        </header>

        {error && (
          <div role="alert" className="mb-6 rounded-xl border border-[#e7c8c3] bg-[#fff5f2] p-4 text-sm text-[#843e47]">
            <p>{error}</p>
            <button type="button" onClick={() => setAttempt(value => value + 1)} className="mt-2 font-medium underline underline-offset-4">נסו שוב</button>
            <Link href="/" className="mr-4 underline underline-offset-4">לעמוד ההתחברות</Link>
          </div>
        )}
        {bookingMessage && !bookingOpen && (
          <p role={bookingMessage === 'התור נקבע בהצלחה.' ? 'status' : 'alert'} className={`mb-6 rounded-xl border px-4 py-3 text-sm ${bookingMessage === 'התור נקבע בהצלחה.' ? 'border-[#d9e5d8] bg-[#f5f8f2] text-[#48634b]' : 'border-[#e7c8c3] bg-[#fff5f2] text-[#843e47]'}`}>
            {bookingMessage}
            {customerManagementLink && (
              <span className="mt-3 flex flex-wrap items-center gap-3">
                <a href={customerManagementLink} dir="ltr" className="max-w-full break-all text-xs underline underline-offset-4">קישור ניהול התור</a>
                <button type="button" onClick={copyCustomerManagementLink} className="rounded-lg border border-[#d9e5d8] bg-white px-3 py-2 text-xs font-medium text-[#48634b]">
                  {managementLinkCopied ? 'הועתק ✓' : 'העתקת קישור ללקוח/ה'}
                </button>
              </span>
            )}
          </p>
        )}

        {loading && <p role="status" className="py-12 text-center text-sm text-[#806e70]">טוען את נתוני העסק...</p>}

        {!loading && business && (
          <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_268px] lg:gap-8">
            <aside className="order-2 space-y-5 lg:order-2">
              <nav aria-label="ניווט ראשי" className="hidden rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/90 p-3 shadow-[0_8px_24px_rgba(75,38,46,0.05)] lg:block">
                <p className="mb-2 px-3 pt-2 text-[10px] font-semibold tracking-[0.12em] text-[#a18779]">ניהול העסק</p>
                <div className="space-y-1">{navigationItems()}</div>
              </nav>

              {bookingLinkCard}

              {business.address && (
                <a href={`https://www.waze.com/ul?q=${encodeURIComponent(business.address)}&navigate=yes`} target="_blank" rel="noopener noreferrer" className="flex items-center gap-3 rounded-xl border border-[#eadbd2] bg-[#fffdfa]/80 px-4 py-3 text-xs text-[#725d5e] transition hover:bg-white">
                  <span className="grid size-8 place-items-center rounded-lg bg-[#f4e9e2] text-base text-[#704251]" aria-hidden="true">⌖</span>
                  <span><span className="block font-medium">כתובת העסק</span><span className="mt-0.5 block truncate text-[#978486]">{business.address}</span></span>
                </a>
              )}
            </aside>

            <div className="order-1 min-w-0 lg:order-1">
              {activeView === 'calendar' && (
                <div className="space-y-6">
                  <section aria-label="סיכום היום" className="grid grid-cols-2 gap-3 sm:gap-4">
                    <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 shadow-[0_8px_22px_rgba(75,38,46,0.05)] sm:p-5">
                      <p className="text-xs font-medium text-[#8b7475]">תורים ביומן היום</p>
                      <p className="mt-2 text-3xl font-semibold leading-none text-[#562237]">{todayAppointments.length}</p>
                      <p className="mt-2 text-[11px] text-[#a18d8b]">{todayBookedMinutes ? `${Math.floor(todayBookedMinutes / 60)} ש׳ ${todayBookedMinutes % 60 ? `${todayBookedMinutes % 60} ד׳` : ''} משוריינות` : 'ללא זמן משוריין'}</p>
                    </div>
                    <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 shadow-[0_8px_22px_rgba(75,38,46,0.05)] sm:p-5">
                      <p className="text-xs font-medium text-[#8b7475]">שווי לפי מחירון</p>
                      <p className="mt-2 text-2xl font-semibold leading-none text-[#6a4a3a] sm:text-3xl">{todayAppointments.length ? formatCurrency(todayPriceListValue) : '—'}</p>
                      <p className="mt-2 text-[11px] text-[#a18d8b]">לפי התעריף הנוכחי, לא גבייה</p>
                    </div>
                  </section>

                  <section className="overflow-hidden rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/90 shadow-[0_8px_24px_rgba(75,38,46,0.05)]">
                    <div className="flex flex-wrap items-center justify-between gap-3 border-b border-[#f0e5de] px-4 py-4 sm:px-5">
                      <div>
                        <p className="text-[10px] font-semibold tracking-[0.12em] text-[#a18476]">בחירת יום</p>
                        <p className="mt-1 text-xs text-[#7e696c]">{formatJerusalemDate(selectedDate, { month: 'long', year: 'numeric' })}</p>
                      </div>
                      <div className="flex items-center gap-1">
                        <button type="button" aria-label="יום קודם" title="יום קודם" onClick={() => setSelectedDate(date => shiftDateKey(date, -1))} className="grid size-8 place-items-center rounded-full border border-[#e5d5cb] text-base text-[#704454] transition hover:bg-[#f7eeea] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]">›</button>
                        <button type="button" aria-label="שבוע קודם" title="שבוע קודם" onClick={() => setSelectedDate(date => shiftDateKey(date, -7))} className="grid size-8 place-items-center rounded-full border border-[#e5d5cb] text-base text-[#704454] transition hover:bg-[#f7eeea] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]">»</button>
                        <button type="button" onClick={() => setSelectedDate(todayDate)} className="rounded-full px-2.5 py-2 text-xs font-medium text-[#7e5661] hover:bg-[#f8efea]">היום</button>
                        <button type="button" aria-label="שבוע הבא" title="שבוע הבא" onClick={() => setSelectedDate(date => shiftDateKey(date, 7))} className="grid size-8 place-items-center rounded-full border border-[#e5d5cb] text-base text-[#704454] transition hover:bg-[#f7eeea] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]">«</button>
                        <button type="button" aria-label="יום הבא" title="יום הבא" onClick={() => setSelectedDate(date => shiftDateKey(date, 1))} className="grid size-8 place-items-center rounded-full border border-[#e5d5cb] text-base text-[#704454] transition hover:bg-[#f7eeea] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867]">‹</button>
                      </div>
                    </div>
                    <div className="flex gap-1 overflow-x-auto px-3 py-3 sm:justify-between sm:px-5" aria-label="בחירת תאריך בשבוע">
                      {weekDays.map(date => {
                        const active = date === selectedDate;
                        return (
                          <button key={date} type="button" aria-pressed={active} onClick={() => setSelectedDate(date)} className={`flex min-w-[45px] flex-1 flex-col items-center gap-1 rounded-xl px-2 py-2.5 transition sm:min-w-[54px] ${active ? 'bg-[#5a2439] text-white shadow-[0_7px_16px_rgba(88,35,56,0.18)]' : date === todayDate ? 'bg-[#f3e7df] text-[#63364a]' : 'text-[#846f70] hover:bg-[#f8f0eb]'}`}>
                            <span className="text-[10px]">{formatJerusalemDate(date, { weekday: 'short' })}</span>
                            <span className="text-sm font-semibold">{formatJerusalemDate(date, { day: 'numeric' })}</span>
                          </button>
                        );
                      })}
                    </div>
                  </section>

                  <section className="space-y-4">
                    <div className="flex flex-wrap items-end justify-between gap-3 px-1">
                      <div>
                        <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">היום שלך, בקצב שלך</p>
                        <h2 className="text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">היומן שלי</h2>
                        <p className="mt-1 text-xs text-[#8a7576]">{selectedDateLabel}</p>
                      </div>
                      <button type="button" onClick={() => openBookingModal()} className="inline-flex min-h-11 items-center justify-center gap-2 rounded-xl bg-[#5a2439] px-4 py-2.5 text-sm font-semibold text-white shadow-[0_9px_20px_rgba(88,35,56,0.16)] transition hover:-translate-y-0.5 hover:bg-[#6b2d44] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] focus-visible:ring-offset-2">
                        <span className="text-lg leading-none" aria-hidden="true">＋</span>
                        <span>תור חדש</span>
                      </button>
                    </div>

                    {selectedAppointments.length === 0 ? (
                      <div className="rounded-2xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/70 px-5 py-12 text-center">
                        <span className="mx-auto grid size-12 place-items-center rounded-full bg-[#f3e8e1] text-xl text-[#815461]" aria-hidden="true">◷</span>
                        <h3 className="mt-4 text-sm font-semibold text-[#5a3441]">אין תורים להצגה ביום הזה</h3>
                        <p className="mt-1 text-xs text-[#927d7e]">בחרו יום אחר ביומן או שתפו את הקישור להזמנות</p>
                      </div>
                    ) : (
                      <ol className="relative space-y-3 before:absolute before:bottom-5 before:right-[43px] before:top-5 before:w-px before:bg-[#e5d6cc] sm:before:right-[51px]">
                        {selectedAppointments.map((appointment, index) => {
                          const service = serviceById.get(appointment.service_id);
                          const duration = appointmentDuration(appointment);
                          const status = appointmentStatus(appointment.status);
                          const price = Number(service?.price);
                          const hasPrice = service?.price != null && Number.isFinite(price) && price >= 0;
                          const cancelled = appointment.status === 'cancelled';
                          return (
                            <li key={appointment.id || `${appointment.start_time}-${index}`} className="relative flex gap-3 sm:gap-4">
                              <div className="w-[74px] shrink-0 pt-4 text-left sm:w-[88px]">
                                <p className="text-sm font-semibold tabular-nums text-[#603649]">{formatJerusalemTime(appointment.start_time)}</p>
                                <p className="mt-1 text-[10px] tabular-nums text-[#a18d8b]">{formatJerusalemTime(appointment.end_time)}</p>
                              </div>
                              <span className={`z-10 mt-[19px] grid size-3 shrink-0 place-items-center rounded-full border-2 border-[#f7f2ee] ${cancelled ? 'bg-[#c8b9b5]' : 'bg-[#a87d67]'}`} aria-hidden="true" />
                              <article className={`min-w-0 flex-1 rounded-2xl border bg-[#fffdfa] p-4 shadow-[0_7px_20px_rgba(72,37,47,0.045)] sm:p-5 ${cancelled ? 'border-[#ebe4df] opacity-70' : 'border-[#eadbd2]'}`}>
                                <div className="flex flex-wrap items-start justify-between gap-2">
                                  <div className="min-w-0">
                                    <h3 className="truncate text-sm font-semibold text-[#4b2733] sm:text-base">{appointment.customer_name || 'לקוח/ה'}</h3>
                                    {appointment.customer_phone && <p dir="ltr" className="mt-1 text-right text-[11px] text-[#9a8482]">{appointment.customer_phone}</p>}
                                  </div>
                                  <span className={`shrink-0 rounded-full px-2.5 py-1 text-[10px] font-medium ${status.className === 'scheduled' ? 'bg-[#f3e8dc] text-[#815d3d]' : status.className === 'completed' ? 'bg-[#edf2e9] text-[#59704c]' : status.className === 'cancelled' ? 'bg-[#f1ece9] text-[#877775]' : status.className === 'no_show' ? 'bg-[#f8e8e5] text-[#985c59]' : 'bg-[#f2eeeb] text-[#776a69]'}`}>
                                    {status.label}
                                  </span>
                                </div>
                                {appointment.cancelled_at && (
                                  <div className="mt-3 rounded-lg bg-[#f8f3ef] px-3 py-2 text-[11px] leading-5 text-[#806c6e]">
                                    <p>{appointment.cancelled_by === 'customer' ? 'בוטל/ה על ידי הלקוח/ה' : 'בוטל על ידי העסק'} · {formatJerusalemDate(jerusalemDateKey(new Date(appointment.cancelled_at)), { day: 'numeric', month: 'short' })} {formatJerusalemTime(appointment.cancelled_at)}</p>
                                    {appointment.cancellation_reason && <p className="mt-1 break-words">{appointment.cancellation_reason}</p>}
                                  </div>
                                )}
                                <div className="mt-3 flex flex-wrap items-center gap-x-3 gap-y-1 border-t border-[#f0e7e1] pt-3 text-xs text-[#796568]">
                                  <span className="font-medium text-[#63434b]">{service?.name || 'שירות'}</span>
                                  {duration != null && <span>{duration} דקות</span>}
                                  {hasPrice && <span className="mr-auto text-[#755444]">{formatCurrency(price)} <span className="text-[10px] text-[#a18d8b]">מחירון</span></span>}
                                </div>
                                {appointment.status === 'scheduled' && (
                                  <div className="mt-4 border-t border-[#f0e7e1] pt-3">
                                    <div className="flex flex-wrap gap-2">
                                      <button type="button" onClick={() => transitionAppointment(appointment.id, 'completed')} disabled={appointmentSavingId === appointment.id} className="rounded-lg border border-[#d7e1d2] bg-[#f4f7f0] px-3 py-2 text-xs font-medium text-[#59704c] transition hover:bg-[#edf2e9] disabled:cursor-wait disabled:opacity-50">הושלם</button>
                                      <button type="button" onClick={() => transitionAppointment(appointment.id, 'cancelled')} disabled={appointmentSavingId === appointment.id} className="rounded-lg border border-[#eadbd2] bg-white px-3 py-2 text-xs font-medium text-[#806c6e] transition hover:bg-[#f8f3ef] disabled:cursor-wait disabled:opacity-50">ביטול</button>
                                      <button type="button" onClick={() => transitionAppointment(appointment.id, 'no_show')} disabled={appointmentSavingId === appointment.id} className="rounded-lg border border-[#ecd5d1] bg-[#fff8f6] px-3 py-2 text-xs font-medium text-[#985c59] transition hover:bg-[#fdf1ee] disabled:cursor-wait disabled:opacity-50">לא הגיע/ה</button>
                                      <button type="button" onClick={() => beginReschedule(appointment)} disabled={appointmentSavingId === appointment.id} className="rounded-lg border border-[#e5d5cb] bg-white px-3 py-2 text-xs font-medium text-[#684150] transition hover:bg-[#f7eeea] disabled:cursor-wait disabled:opacity-50">שינוי מועד</button>
                                    </div>
                                    {appointmentActionMessage?.appointmentId === appointment.id && (
                                      <p role="alert" className="mt-3 rounded-lg bg-[#fff5f2] px-3 py-2 text-xs text-[#843e47]">{appointmentActionMessage.text}</p>
                                    )}
                                    {reschedulingAppointmentId === appointment.id && (
                                      <form onSubmit={saveReschedule} className="mt-4 space-y-3 rounded-xl bg-[#faf6f2] p-3">
                                        <div className="grid gap-3 sm:grid-cols-2">
                                          <label className="block space-y-1.5">
                                            <span className="block text-[11px] font-medium text-[#6e595d]">שירות</span>
                                            <select required value={rescheduleServiceId || ''} onChange={event => { setRescheduleServiceId(event.target.value || null); setRescheduleTime(''); }} className="w-full rounded-lg border border-[#e3d5cd] bg-white px-3 py-2.5 text-xs text-[#4b2733] outline-none focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]">
                                              <option value="" disabled>בחירת שירות</option>
                                              {activeServices.map(activeService => <option key={activeService.id} value={activeService.id}>{activeService.name} · {activeService.duration_minutes} דקות</option>)}
                                            </select>
                                          </label>
                                          <label className="block space-y-1.5">
                                            <span className="block text-[11px] font-medium text-[#6e595d]">תאריך</span>
                                            <input type="date" required min={todayDate} value={rescheduleDate} onChange={event => { setRescheduleDate(event.target.value); setRescheduleTime(''); }} className="w-full rounded-lg border border-[#e3d5cd] bg-white px-3 py-2.5 text-xs text-[#4b2733] outline-none focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                                          </label>
                                        </div>
                                        {rescheduleSlotsLoading && <p role="status" className="text-xs text-[#806d70]">בודקים זמינות...</p>}
                                        {rescheduleSlotsError && (
                                          <p role="alert" className="text-xs text-[#985c59]">
                                            {rescheduleSlotsError}{' '}
                                            <button type="button" onClick={() => setRescheduleSlotAttempt(value => value + 1)} className="font-semibold underline underline-offset-4">נסו שוב</button>
                                          </p>
                                        )}
                                        {rescheduleDate && rescheduleServiceId && !rescheduleSlotsLoading && !rescheduleSlotsError && rescheduleSlots.length === 0 && <p role="status" className="text-xs text-[#985c59]">אין שעות פנויות במועד שנבחר.</p>}
                                        {rescheduleSlots.length > 0 && !rescheduleSlotsLoading && !rescheduleSlotsError && (
                                          <fieldset>
                                            <legend className="mb-2 text-[11px] font-medium text-[#6e595d]">שעה פנויה</legend>
                                            <div className="grid grid-cols-3 gap-2 sm:grid-cols-4">
                                              {rescheduleSlots.map(slot => (
                                                <button key={slot.start_at} type="button" aria-pressed={rescheduleTime === slot.local_label} onClick={() => setRescheduleTime(slot.local_label)} className={`rounded-lg border px-2 py-2 text-xs font-semibold tabular-nums transition ${rescheduleTime === slot.local_label ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#e5d5cb] bg-white text-[#684150] hover:bg-[#f7eeea]'}`}>
                                                  {slot.local_label}
                                                </button>
                                              ))}
                                            </div>
                                          </fieldset>
                                        )}
                                        <div className="flex justify-end gap-2">
                                          <button type="button" onClick={cancelReschedule} className="rounded-lg border border-[#e5d5cb] px-3 py-2 text-xs font-medium text-[#684150] hover:bg-white">סגירה</button>
                                          <button type="submit" disabled={rescheduleSaving || !rescheduleTime || !rescheduleServiceId} className="rounded-lg bg-[#5a2439] px-3 py-2 text-xs font-semibold text-white transition hover:bg-[#6b2d44] disabled:cursor-wait disabled:opacity-50">{rescheduleSaving ? 'שומרים...' : 'שמירת מועד'}</button>
                                        </div>
                                      </form>
                                    )}
                                  </div>
                                )}
                              </article>
                            </li>
                          );
                        })}
                      </ol>
                    )}
                  </section>
                </div>
              )}

              {activeView === 'customers' && (
                <section className="space-y-5">
                  {selectedCustomer ? (
                    <>
                      <button type="button" onClick={() => setCustomerDetailKey(null)} className="inline-flex items-center gap-1.5 text-xs font-medium text-[#8b5867] transition hover:text-[#5a2439]">
                        <span aria-hidden="true">→</span> חזרה לרשימת הלקוחות
                      </button>

                      <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.06)] sm:p-6">
                        <div className="flex flex-wrap items-start justify-between gap-4">
                          <div className="flex min-w-0 items-center gap-3">
                            <span className="grid size-12 shrink-0 place-items-center rounded-full bg-[#f3e8e1] text-lg font-semibold text-[#6e3746]" aria-hidden="true">{selectedCustomer.name.trim().slice(0, 1)}</span>
                            <div className="min-w-0">
                              <h2 className="truncate text-xl font-semibold text-[#4c2031] sm:text-2xl">{selectedCustomer.name}</h2>
                              {selectedCustomer.phone ? <p dir="ltr" className="mt-1 text-right text-xs text-[#887477]">{selectedCustomer.phone}</p> : <p className="mt-1 text-[11px] text-[#a18d8b]">ללא מספר טלפון</p>}
                            </div>
                          </div>
                          <button type="button" onClick={() => openBookingModal(selectedCustomer.key)} className="inline-flex min-h-11 shrink-0 items-center justify-center gap-2 rounded-xl bg-[#5a2439] px-4 py-2.5 text-sm font-semibold text-white shadow-[0_9px_20px_rgba(88,35,56,0.16)] transition hover:-translate-y-0.5 hover:bg-[#6b2d44] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] focus-visible:ring-offset-2">
                            <span className="text-lg leading-none" aria-hidden="true">＋</span>
                            <span>קביעת תור</span>
                          </button>
                        </div>

                        <div className="mt-5 grid grid-cols-3 gap-3 border-t border-[#f0e7e1] pt-4 text-center">
                          <div>
                            <p className="text-lg font-semibold text-[#562237]">{selectedCustomer.visits}</p>
                            <p className="mt-1 text-[10px] text-[#a18d8b]">ביקורים</p>
                          </div>
                          <div>
                            <p className="truncate text-sm font-semibold text-[#562237]">{selectedCustomer.usualService || '—'}</p>
                            <p className="mt-1 text-[10px] text-[#a18d8b]">שירות מועדף</p>
                          </div>
                          <div>
                            <p className="text-sm font-semibold text-[#562237]">{formatJerusalemDate(jerusalemDateKey(new Date(selectedCustomer.lastAppointment)), { day: 'numeric', month: 'short' })}</p>
                            <p className="mt-1 text-[10px] text-[#a18d8b]">ביקור אחרון</p>
                          </div>
                        </div>
                      </div>

                      <div className="space-y-3">
                        <h3 className="px-1 text-sm font-semibold text-[#573443]">היסטוריית תורים</h3>
                        <ol className="space-y-3">
                          {selectedCustomer.appointments.map((appointment, index) => {
                            const service = serviceById.get(appointment.service_id);
                            const status = appointmentStatus(appointment.status);
                            return (
                              <li key={appointment.id || `${appointment.start_time}-${index}`} className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 shadow-[0_7px_20px_rgba(72,37,47,0.045)]">
                                <div className="flex flex-wrap items-start justify-between gap-2">
                                  <div className="min-w-0">
                                    <p className="text-sm font-semibold text-[#4b2733]">{formatJerusalemDate(jerusalemDateKey(new Date(appointment.start_time)), { day: 'numeric', month: 'long', year: 'numeric' })}</p>
                                    <p className="mt-0.5 text-xs tabular-nums text-[#a18d8b]">{formatJerusalemTime(appointment.start_time)}</p>
                                  </div>
                                  <span className={`shrink-0 rounded-full px-2.5 py-1 text-[10px] font-medium ${status.className === 'scheduled' ? 'bg-[#f3e8dc] text-[#815d3d]' : status.className === 'completed' ? 'bg-[#edf2e9] text-[#59704c]' : status.className === 'cancelled' ? 'bg-[#f1ece9] text-[#877775]' : status.className === 'no_show' ? 'bg-[#f8e8e5] text-[#985c59]' : 'bg-[#f2eeeb] text-[#776a69]'}`}>
                                    {status.label}
                                  </span>
                                </div>
                                <p className="mt-3 border-t border-[#f0e7e1] pt-3 text-xs font-medium text-[#63434b]">{service?.name || 'שירות'}</p>
                              </li>
                            );
                          })}
                        </ol>
                      </div>
                    </>
                  ) : (
                    <>
                      <header className="flex flex-wrap items-end justify-between gap-3">
                        <div>
                          <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">מבוסס על התורים בעסק</p>
                          <h2 className="text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">הלקוחות שלי</h2>
                          <p className="mt-2 text-xs leading-5 text-[#897476]">היסטוריית התורים מחוברת ללקוח העסקי. תורים היסטוריים ללא קישור ללקוח נשארים בנפרד.</p>
                        </div>
                        <span className="shrink-0 rounded-full bg-[#f3e8e1] px-3 py-1.5 text-xs font-semibold text-[#75505a]">{customerSummaries.length} לקוחות</span>
                      </header>

                      {customerSummaries.length > 0 && (
                        <label className="block">
                          <span className="sr-only">חיפוש לקוח לפי שם או טלפון</span>
                          <input
                            type="search"
                            value={customerSearch}
                            onChange={event => setCustomerSearch(event.target.value)}
                            placeholder="חיפוש לפי שם או טלפון"
                            className="w-full rounded-xl border border-[#e3d5cd] bg-white px-4 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]"
                          />
                        </label>
                      )}

                      {customerSummaries.length === 0 ? (
                        <div className="rounded-2xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/75 px-5 py-12 text-center text-sm text-[#846f70]">לקוחות יופיעו כאן לאחר שייקבעו תורים.</div>
                      ) : filteredCustomerSummaries.length === 0 ? (
                        <div className="rounded-2xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/75 px-5 py-12 text-center text-sm text-[#846f70]">לא נמצאו לקוחות התואמים לחיפוש.</div>
                      ) : (
                        <div className="grid gap-3 sm:grid-cols-2">
                          {filteredCustomerSummaries.map(customer => (
                            <article key={customer.key}>
                              <button
                                type="button"
                                onClick={() => setCustomerDetailKey(customer.key)}
                                className="w-full rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 text-right shadow-[0_7px_20px_rgba(72,37,47,0.045)] transition hover:-translate-y-0.5 hover:border-[#d8b9a5] hover:shadow-[0_10px_26px_rgba(72,37,47,0.09)] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#8b5867] sm:p-5"
                              >
                                <div className="flex items-start justify-between gap-3">
                                  <div className="flex min-w-0 items-center gap-3">
                                    <span className="grid size-10 shrink-0 place-items-center rounded-full bg-[#f3e8e1] text-sm font-semibold text-[#6e3746]" aria-hidden="true">{customer.name.trim().slice(0, 1)}</span>
                                    <div className="min-w-0">
                                      <h3 className="truncate text-sm font-semibold text-[#4b2733]">{customer.name}</h3>
                                      {customer.phone ? <p dir="ltr" className="mt-1 text-right text-xs text-[#887477]">{customer.phone}</p> : <p className="mt-1 text-[11px] text-[#a18d8b]">ללא מספר טלפון</p>}
                                    </div>
                                  </div>
                                  <span className="shrink-0 rounded-full bg-[#f3e8e1] px-2.5 py-1 text-[10px] text-[#75505a]">{customer.visits} תורים</span>
                                </div>
                                <div className="mt-4 border-t border-[#f0e7e1] pt-3 text-xs text-[#806c6e]">
                                  <p>תור אחרון: {formatJerusalemDate(jerusalemDateKey(new Date(customer.lastAppointment)), { day: 'numeric', month: 'short' })} · {formatJerusalemTime(customer.lastAppointment)}</p>
                                  {customer.usualService && <p className="mt-2 truncate">שירות קבוע: {customer.usualService}</p>}
                                  {(customer.cancelled > 0 || customer.noShow > 0) && <p className="mt-2 text-[#9b716c]">{customer.cancelled ? `${customer.cancelled} ביטולים` : ''}{customer.cancelled && customer.noShow ? ' · ' : ''}{customer.noShow ? `${customer.noShow} אי-הגעה` : ''}</p>}
                                </div>
                              </button>
                            </article>
                          ))}
                        </div>
                      )}
                    </>
                  )}
                </section>
              )}


              {activeView === 'smart-fill' && (
                <section className="overflow-hidden rounded-2xl border border-[#e7d6cc] bg-[#fffdfa]/95 shadow-[0_10px_28px_rgba(72,37,47,0.07)]">
                  <div className="border-b border-[#eee2db] bg-[#f8f0eb] px-5 py-5 sm:px-7">
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <div>
                        <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#9d7d6d]">ממלאים את היומן, לא רק מנהלים אותו</p>
                        <h2 className="text-[25px] font-semibold text-[#4c2031]">Smart Fill</h2>
                      </div>
                      <span className="rounded-full border border-[#ddc7b8] bg-[#fffdfa] px-3 py-1.5 text-[10px] font-medium text-[#86604f]">תצוגה מקדימה · עדיין לא פעיל</span>
                    </div>
                  </div>
                  <div className="space-y-6 p-5 sm:p-7">
                    <p className="max-w-2xl text-sm leading-7 text-[#725f62]">Smart Fill נועד לעזור לזהות זמן שהתפנה, להציע לקוחות רלוונטיים מתוך היסטוריית העסק, ולהכין הודעה לשיתוף באישור שלך.</p>
                    <div className="grid gap-3 md:grid-cols-3">
                      {[
                        ['01', 'זמן שהתפנה', 'זיהוי פתיחה רק לאחר בדיקת זמינות אמיתית'],
                        ['02', 'לקוחות רלוונטיים', 'התאמה לפי היסטוריית שירות וביקורים'],
                        ['03', 'הודעה לשיתוף', 'סיוע AI בניסוח, באישור העסק וללא שליחה אוטומטית'],
                      ].map(([number, title, detail]) => (
                        <div key={number} className="rounded-xl border border-[#eee1d9] bg-[#fffdfa] p-4">
                          <span className="text-[10px] font-semibold tracking-[0.12em] text-[#a17e6d]">{number}</span>
                          <h3 className="mt-3 text-sm font-semibold text-[#573443]">{title}</h3>
                          <p className="mt-1 text-xs leading-5 text-[#8d7a7b]">{detail}</p>
                        </div>
                      ))}
                    </div>
                    <div className="rounded-xl border border-[#e9ddd6] bg-[#faf6f2] p-4 text-xs leading-6 text-[#806d70]">
                      אין כרגע הצעות או לקוחות מדורגים. זיהוי זמינות, דירוג והודעות דורשים מנגנון שרת מאומת שעדיין אינו מחובר. ביטול שמופיע בהיסטוריה אינו מוצג כחלון פנוי.
                    </div>
                    <button type="button" disabled className="cursor-not-allowed rounded-xl bg-[#d9c9c1] px-4 py-3 text-sm font-medium text-white" aria-label="Smart Fill עדיין לא זמין">
                      Find customers · בקרוב
                    </button>
                  </div>
                </section>
              )}

              {activeView === 'services' && (
                <section className="space-y-5">
                  <header className="flex flex-wrap items-end justify-between gap-3">
                    <div>
                      <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">הטיפולים והתמחור שלך</p>
                      <h2 className="text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">שירותים</h2>
                    </div>
                    <button type="button" onClick={openNewServiceForm} className="shrink-0 rounded-xl bg-[#5a2439] px-5 py-3 text-sm font-semibold text-white shadow-[0_7px_20px_rgba(90,36,57,0.25)] transition hover:bg-[#6b2d44]">＋ שירות חדש</button>
                  </header>

                  <form ref={serviceFormRef} onSubmit={saveService} className="space-y-4 rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 shadow-[0_7px_20px_rgba(72,37,47,0.045)] sm:p-5">
                    <div className="flex items-center justify-between gap-3">
                      <h3 className="text-sm font-semibold text-[#573443]">{editingServiceId ? 'עריכת שירות' : 'הוספת שירות'}</h3>
                      {editingServiceId && <button type="button" onClick={resetServiceForm} className="text-xs text-[#8b6e70] underline underline-offset-4">ביטול עריכה</button>}
                    </div>
                    <div className="grid gap-3 sm:grid-cols-3">
                      <label className="space-y-1.5 sm:col-span-3">
                        <span className="block text-xs font-medium text-[#6e595d]">שם השירות</span>
                        <input ref={serviceNameInputRef} required maxLength={80} value={serviceForm.name} onChange={event => setServiceForm(current => ({ ...current, name: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="לדוגמה: תספורת ועיצוב" />
                      </label>
                      <label className="space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">משך בדקות</span>
                        <input required type="number" min="1" step="1" value={serviceForm.duration} onChange={event => setServiceForm(current => ({ ...current, duration: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                      </label>
                      <label className="space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">מחיר בש״ח</span>
                        <input required type="number" min="0" step="0.01" value={serviceForm.price} onChange={event => setServiceForm(current => ({ ...current, price: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="0" />
                      </label>
                      <div className="flex items-end">
                        <button type="submit" disabled={serviceSaving} className="w-full rounded-xl bg-[#5a2439] px-4 py-3 text-sm font-semibold text-white transition hover:bg-[#6b2d44] disabled:cursor-wait disabled:opacity-60">{serviceSaving ? 'שומר...' : editingServiceId ? 'שמירת שינויים' : 'הוספת שירות'}</button>
                      </div>
                    </div>
                    {serviceMessage && <p role="status" className="text-xs text-[#765d61]">{serviceMessage}</p>}
                  </form>

                  {services.length === 0 ? (
                    <div className="rounded-2xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/70 px-5 py-10 text-center text-sm text-[#846f70]">עדיין לא הוגדרו שירותים.</div>
                  ) : (
                    <div className="grid gap-3 sm:grid-cols-2">
                      {services.map(service => (
                        <article key={service.id} className="flex items-center justify-between gap-3 rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 shadow-[0_7px_20px_rgba(72,37,47,0.045)]">
                          <div className="min-w-0">
                            <h3 className="truncate text-sm font-semibold text-[#4b2733]">{service.name}</h3>
                            <p className="mt-1 text-xs text-[#877477]">{service.duration_minutes} דקות <span className="mx-1 text-[#c5b2a8]">·</span> {formatCurrency(Number(service.price))}</p>
                            {!service.is_active && <p className="mt-1 text-[10px] font-medium text-[#9b716c]">השירות מושהה ולא מוצע להזמנה</p>}
                          </div>
                          <div className="flex shrink-0 items-center gap-2">
                            <button type="button" onClick={() => toggleServiceActive(service)} disabled={serviceSaving} aria-pressed={service.is_active} className="rounded-lg border border-[#e2d3ca] px-3 py-2 text-xs font-medium text-[#684150] transition hover:bg-[#f8efea] disabled:cursor-wait disabled:opacity-50">{service.is_active ? 'השהיה' : 'הפעלה'}</button>
                            <button type="button" onClick={() => editService(service)} className="rounded-lg border border-[#e2d3ca] px-3 py-2 text-xs font-medium text-[#684150] transition hover:bg-[#f8efea]">עריכה</button>
                          </div>
                        </article>
                      ))}
                    </div>
                  )}
                </section>
              )}

              {activeView === 'business' && (
                <section className="space-y-5">
                  <header>
                    <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">פרטי העסק</p>
                    <h2 className="text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">העסק שלי</h2>
                  </header>
                  <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.05)] sm:p-7">
                    <p className="text-xs text-[#9a8076]">שם העסק</p>
                    <h3 className="mt-1 text-xl font-semibold text-[#512135]">{business.business_name}</h3>
                    <div className="mt-5 grid gap-4 border-t border-[#f0e5de] pt-5 sm:grid-cols-2">
                      <div><p className="text-[11px] text-[#9a8076]">כתובת לעמוד ההזמנות</p><Link dir="ltr" className="mt-1 inline-block text-sm text-[#704454] underline underline-offset-4" href={`/${encodeURIComponent(business.slug)}`} target="_blank" rel="noopener noreferrer">/{business.slug}</Link></div>
                      {business.address && <div><p className="text-[11px] text-[#9a8076]">כתובת העסק</p><p className="mt-1 text-sm text-[#654f54]">{business.address}</p></div>}
                    </div>
                  </div>
                  <BusinessInformationForm
                    business={business}
                    onSaved={values => setBusiness(current => current ? { ...current, ...values } : current)}
                  />
                  <form onSubmit={saveCancellationNotice} className="space-y-4 rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-5 shadow-[0_8px_24px_rgba(75,38,46,0.05)]">
                    <div>
                      <h3 className="text-sm font-semibold text-[#4c2031]">מדיניות ביטול עצמי</h3>
                      <p className="mt-1 text-xs leading-5 text-[#897477]">הלקוח/ה יוכלו לבטל דרך קישור הניהול עד מספר השעות הזה לפני התור. אפס מאפשר ביטול עד שעת התור.</p>
                    </div>
                    <label className="block max-w-xs space-y-1.5">
                      <span className="block text-xs font-medium text-[#6e595d]">שעות לפני התור</span>
                      <input type="number" min="0" max="720" step="1" required value={cancellationNoticeHours} onChange={event => setCancellationNoticeHours(event.target.value)} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                    </label>
                    <button type="submit" disabled={cancellationSettingsSaving} className="rounded-xl bg-[#5a2439] px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-[#6b2d44] disabled:cursor-wait disabled:opacity-50">{cancellationSettingsSaving ? 'שומרים...' : 'שמירת מדיניות'}</button>
                    {cancellationSettingsMessage && <p role="status" className="text-xs text-[#765d61]">{cancellationSettingsMessage}</p>}
                  </form>
                  {bookingLinkCard}
                </section>
              )}
            </div>
          </div>
        )}
      </div>

      {!loading && business && (
        <nav aria-label="ניווט תחתון" className="fixed inset-x-0 bottom-0 z-20 border-t border-[#e6d8cf] bg-[#fffdfa]/95 px-2 pb-[max(env(safe-area-inset-bottom),8px)] pt-2 shadow-[0_-8px_24px_rgba(61,35,42,0.07)] backdrop-blur-lg lg:hidden">
          <div className="mx-auto flex max-w-lg items-stretch gap-1">{navigationItems(true)}</div>
        </nav>
      )}

      {bookingOpen && business && (
        <div className="fixed inset-0 z-40 flex items-end justify-center bg-[#2b1219]/50 backdrop-blur-sm sm:items-center sm:p-4" role="dialog" aria-modal="true" aria-label="קביעת תור חדש">
          <div className="max-h-[92svh] w-full max-w-lg overflow-y-auto rounded-t-3xl border border-[#eadbd2] bg-[#f7f2ee] shadow-[0_-20px_50px_rgba(43,18,25,0.25)] sm:max-h-[88svh] sm:rounded-3xl sm:shadow-[0_24px_60px_rgba(43,18,25,0.25)]">
            <div className="sticky top-0 z-10 flex items-center justify-between gap-3 border-b border-[#eadbd2] bg-[#fffdfa]/95 px-5 py-4 backdrop-blur">
              <div className="min-w-0">
                <p className="text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">קביעת תור חדש</p>
                <h2 className="truncate text-lg font-semibold text-[#4c2031]">{business.business_name}</h2>
              </div>
              <button type="button" onClick={closeBookingModal} aria-label="סגירה" className="grid size-9 shrink-0 place-items-center rounded-full border border-[#e5d5cb] text-[#704454] transition hover:bg-[#f7eeea]">✕</button>
            </div>

            <div className="flex items-center gap-1.5 px-5 pt-4">
              {bookingSteps.map((step, index) => {
                const currentIndex = bookingSteps.findIndex(s => s.id === bookingStep);
                const done = index < currentIndex;
                const active = index === currentIndex;
                return (
                  <div key={step.id} className="flex flex-1 items-center gap-1.5">
                    <div className={`grid size-6 shrink-0 place-items-center rounded-full text-[10px] font-semibold ${active ? 'bg-[#5a2439] text-white' : done ? 'bg-[#c9a68f] text-white' : 'bg-[#eadbd2] text-[#a1897f]'}`}>{index + 1}</div>
                    <span className={`hidden text-[10px] font-medium sm:block ${active ? 'text-[#4c2031]' : 'text-[#a1897f]'}`}>{step.label}</span>
                    {index < bookingSteps.length - 1 && <span className="h-px flex-1 bg-[#eadbd2]" />}
                  </div>
                );
              })}
            </div>

            {bookingMessage && <p role={bookingMessage === 'התור נקבע בהצלחה.' ? 'status' : 'alert'} className={`mx-5 mt-4 rounded-xl border px-4 py-3 text-xs ${bookingMessage === 'התור נקבע בהצלחה.' ? 'border-[#d9e5d8] bg-[#f5f8f2] text-[#48634b]' : 'border-[#e7c8c3] bg-[#fff5f2] text-[#843e47]'}`}>{bookingMessage}</p>}

            <div className="space-y-5 p-5">
              {bookingStep === 'customer' && (
                <section className="space-y-4">
                  <h3 className="text-sm font-semibold text-[#573443]">בחירת לקוח</h3>
                  <div className="flex gap-2 rounded-xl border border-[#e3d5cd] bg-white p-1">
                    <button type="button" onClick={() => setBookingCustomerMode('existing')} className={`flex-1 rounded-lg py-2 text-xs font-semibold transition ${bookingCustomerMode === 'existing' ? 'bg-[#5a2439] text-white' : 'text-[#684150]'}`}>לקוח קיים</button>
                    <button type="button" onClick={() => setBookingCustomerMode('new')} className={`flex-1 rounded-lg py-2 text-xs font-semibold transition ${bookingCustomerMode === 'new' ? 'bg-[#5a2439] text-white' : 'text-[#684150]'}`}>לקוח חדש</button>
                  </div>

                  {bookingCustomerMode === 'existing' ? (
                    customerSummaries.length === 0 ? (
                      <p className="rounded-xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/70 px-4 py-6 text-center text-xs text-[#846f70]">אין עדיין לקוחות קיימים. אפשר להוסיף לקוח חדש.</p>
                    ) : (
                      <div className="space-y-3">
                        <input type="search" value={bookingCustomerSearch} onChange={event => setBookingCustomerSearch(event.target.value)} placeholder="חיפוש לפי שם או טלפון" className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-2.5 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                        <div className="max-h-64 space-y-2 overflow-y-auto pr-0.5">
                          {bookingCustomerOptions.length === 0 ? (
                            <p className="px-1 text-xs text-[#a1897f]">לא נמצאו לקוחות התואמים לחיפוש.</p>
                          ) : bookingCustomerOptions.map(customer => (
                            <button
                              key={customer.key}
                              type="button"
                              onClick={() => setBookingCustomerKey(customer.key)}
                              className={`flex w-full items-center justify-between gap-3 rounded-xl border px-3 py-2.5 text-right transition ${bookingCustomerKey === customer.key ? 'border-[#5a2439] bg-[#f3e8e1]' : 'border-[#eadbd2] bg-white hover:bg-[#faf5f1]'}`}
                            >
                              <span className="min-w-0">
                                <span className="block truncate text-sm font-semibold text-[#4b2733]">{customer.name}</span>
                                {customer.phone && <span dir="ltr" className="mt-0.5 block text-right text-[11px] text-[#887477]">{customer.phone}</span>}
                              </span>
                              <span className="shrink-0 text-[10px] text-[#9b716c]">{customer.visits} תורים</span>
                            </button>
                          ))}
                        </div>
                      </div>
                    )
                  ) : (
                    <div className="space-y-3">
                      <label className="block space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">שם מלא</span>
                        <input value={bookingNewName} onChange={event => setBookingNewName(event.target.value)} maxLength={80} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="שם הלקוח/ה" />
                      </label>
                      <label className="block space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">טלפון נייד בפורמט בינלאומי</span>
                        <input dir="ltr" inputMode="tel" value={bookingNewPhone} onChange={event => setBookingNewPhone(event.target.value)} maxLength={13} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-left text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="+972501234567" />
                        <span className="block text-[11px] text-[#9a8580]">יש להזין מספר קנוני שמתחיל ב־‎+9725.</span>
                      </label>
                    </div>
                  )}
                </section>
              )}

              {bookingStep === 'service' && (
                <section className="space-y-4">
                  <h3 className="text-sm font-semibold text-[#573443]">בחירת שירות</h3>
                  {activeServices.length === 0 ? (
                    <p className="rounded-xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/70 px-4 py-6 text-center text-xs text-[#846f70]">יש להוסיף שירותים בכרטיסיית &quot;שירותים&quot; לפני קביעת תור.</p>
                  ) : (
                    <div className="space-y-2">
                      {activeServices.map(service => (
                        <button
                          key={service.id}
                          type="button"
                          onClick={() => setBookingServiceId(service.id)}
                          className={`flex w-full items-center justify-between gap-3 rounded-xl border px-4 py-3 text-right transition ${bookingServiceId === service.id ? 'border-[#5a2439] bg-[#f3e8e1]' : 'border-[#eadbd2] bg-white hover:bg-[#faf5f1]'}`}
                        >
                          <span className="min-w-0">
                            <span className="block truncate text-sm font-semibold text-[#4b2733]">{service.name}</span>
                            <span className="mt-0.5 block text-[11px] text-[#887477]">{service.duration_minutes} דקות</span>
                          </span>
                          <span className="shrink-0 text-sm font-semibold text-[#755444]">{formatCurrency(Number(service.price))}</span>
                        </button>
                      ))}
                    </div>
                  )}
                </section>
              )}

              {bookingStep === 'datetime' && (
                <section className="space-y-4">
                  <h3 className="text-sm font-semibold text-[#573443]">בחירת תאריך ושעה</h3>
                  <label className="block space-y-1.5">
                    <span className="block text-xs font-medium text-[#6e595d]">תאריך</span>
                    <input type="date" min={todayDate} value={bookingDate} onChange={event => { setBookingDate(event.target.value); setBookingTime(''); }} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                  </label>

                  {bookingSlotsLoading && <p role="status" className="rounded-xl bg-[#faf6f2] px-4 py-3 text-xs text-[#806d70]">בודקים זמינות במערכת...</p>}
                  {bookingSlotsError && (
                    <div role="alert" className="rounded-xl bg-[#fdf1ee] px-4 py-3 text-xs text-[#985c59]">
                      {bookingSlotsError}{' '}
                      <button type="button" onClick={() => setBookingSlotAttempt(value => value + 1)} className="font-semibold underline underline-offset-4">נסו שוב</button>
                    </div>
                  )}
                  {bookingDate && !bookingSlotsLoading && !bookingSlotsError && bookingSlots.length === 0 && (
                    <p role="status" className="rounded-xl bg-[#fdf1ee] px-4 py-3 text-xs text-[#985c59]">אין שעות פנויות בתאריך זה.</p>
                  )}
                  {bookingDate && !bookingSlotsLoading && !bookingSlotsError && bookingSlots.length > 0 && (
                    <div>
                      <span className="mb-2 block text-xs font-medium text-[#6e595d]">שעות פנויות</span>
                      <div className="grid grid-cols-4 gap-2">
                        {bookingSlots.map(slot => (
                          <button key={slot.start_at} type="button" onClick={() => setBookingTime(slot.local_label)} className={`rounded-xl border px-2.5 py-2.5 text-center text-xs font-semibold transition ${bookingTime === slot.local_label ? 'border-[#5a2439] bg-[#5a2439] text-white' : 'border-[#e5d5cb] bg-white text-[#684150] hover:bg-[#f7eeea]'}`}>
                            {slot.local_label}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}
                </section>
              )}

              {bookingStep === 'confirm' && (
                <section className="space-y-4">
                  <h3 className="text-sm font-semibold text-[#573443]">אישור פרטי התור</h3>
                  <div className="space-y-3 rounded-2xl border border-[#eadbd2] bg-white p-4 text-sm">
                    <div className="flex items-center justify-between gap-3 border-b border-[#f0e7e1] pb-3">
                      <span className="text-xs text-[#9a8076]">לקוח/ה</span>
                      <span className="min-w-0 truncate text-right font-semibold text-[#4b2733]">{bookingCustomerName || '—'}</span>
                    </div>
                    {bookingCustomerPhone && (
                      <div className="flex items-center justify-between gap-3 border-b border-[#f0e7e1] pb-3">
                        <span className="text-xs text-[#9a8076]">טלפון</span>
                        <span dir="ltr" className="font-medium text-[#4b2733]">{bookingCustomerPhone}</span>
                      </div>
                    )}
                    <div className="flex items-center justify-between gap-3 border-b border-[#f0e7e1] pb-3">
                      <span className="text-xs text-[#9a8076]">שירות</span>
                      <span className="text-right font-semibold text-[#4b2733]">{bookingSelectedService?.name || '—'}</span>
                    </div>
                    <div className="flex items-center justify-between gap-3 border-b border-[#f0e7e1] pb-3">
                      <span className="text-xs text-[#9a8076]">משך ומחיר</span>
                      <span className="text-right text-[#4b2733]">{bookingSelectedService ? `${bookingSelectedService.duration_minutes} דקות · ${formatCurrency(Number(bookingSelectedService.price))}` : '—'}</span>
                    </div>
                    <div className="flex items-center justify-between gap-3">
                      <span className="text-xs text-[#9a8076]">תאריך ושעה</span>
                      <span className="text-right font-semibold text-[#4b2733]">{bookingDate ? `${formatJerusalemDate(bookingDate, { day: 'numeric', month: 'long', year: 'numeric' })} · ${bookingTime}` : '—'}</span>
                    </div>
                  </div>

                  <p className="rounded-xl border border-[#e9ddd6] bg-[#faf6f2] p-3 text-xs leading-5 text-[#806d70]">ההזמנה תיבדק מול זמינות העסק, משך השירות והלקוח המשויך לפני השמירה.</p>
                </section>
              )}
            </div>

            <div className="sticky bottom-0 z-10 flex items-center justify-between gap-3 border-t border-[#eadbd2] bg-[#fffdfa]/95 px-5 py-4 backdrop-blur">
              {bookingStep !== 'customer' ? (
                <button type="button" onClick={goBookingBack} className="rounded-xl border border-[#e5d5cb] px-4 py-2.5 text-sm font-medium text-[#684150] transition hover:bg-[#f7eeea]">חזרה</button>
              ) : <span />}

              {bookingStep !== 'confirm' ? (
                <button
                  type="button"
                  onClick={goBookingNext}
                  disabled={
                    (bookingStep === 'customer' && !bookingCustomerReady) ||
                    (bookingStep === 'service' && !bookingSelectedService) ||
                    (bookingStep === 'datetime' && !bookingTime)
                  }
                  className="rounded-xl bg-[#5a2439] px-5 py-2.5 text-sm font-semibold text-white shadow-[0_7px_20px_rgba(90,36,57,0.25)] transition hover:bg-[#6b2d44] disabled:cursor-not-allowed disabled:opacity-40"
                >
                  המשך
                </button>
              ) : (
                <button type="button" onClick={submitOwnerBooking} disabled={bookingSaving || !bookingCustomerReady || !bookingSelectedService || !bookingDate || !bookingTime} className="rounded-xl bg-[#5a2439] px-5 py-2.5 text-sm font-semibold text-white shadow-[0_7px_20px_rgba(90,36,57,0.25)] transition hover:bg-[#6b2d44] disabled:cursor-wait disabled:opacity-50">
                  {bookingSaving ? 'שומרים...' : 'שמירת התור'}
                </button>
              )}
            </div>
          </div>
        </div>
      )}
    </main>
  );
}
