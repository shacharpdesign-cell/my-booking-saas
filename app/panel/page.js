'use client';

import { useEffect, useRef, useState } from 'react';
import Image from 'next/image';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { getSupabase } from '../../lib/supabase';
import { getBusinessModule } from '../../lib/businessModules.mjs';
import BusinessInformationForm from './BusinessInformationForm';
import SettingsTab from './SettingsTab';
import AppearanceSettings from './AppearanceSettings';
import OnboardingWizard from './OnboardingWizard';
import NotificationCenter from './NotificationCenter';
import CommunicationSettings from './CommunicationSettings';
import WaitlistAndReadiness from './WaitlistAndReadiness';
import TrainerModule from '../ui/TrainerModule';
import { isSecureStudioLumaDemoOwner } from '../../lib/demoOwnerAuthorization.mjs';
import { buildBookingWhatsAppMessage, buildWhatsAppUrl, normalizeIsraeliPhone } from '../../lib/whatsapp.mjs';
import { calculateAnalytics } from '../../lib/smartGrowth.mjs';
import CustomerMigrationPanel from './CustomerMigrationPanel';

import {
  JERUSALEM_TIME_ZONE,
  dateKeyAtNoon,
  formatJerusalemDate,
  formatJerusalemTime,
  jerusalemDateKey,
  shiftDateKey,
  weekStarting,
} from '../../lib/panelDateFormatting.mjs';

function offerExpiresAtIso() {
  return new Date(Date.now() + 48 * 60 * 60 * 1000).toISOString();
}

function createManagementToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
}

async function hashManagementToken(token) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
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
  const [personalLocks, setPersonalLocks] = useState([]);
  const [services, setServices] = useState([]);
  const [customers, setCustomers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [demoOwner, setDemoOwner] = useState(false);
  const [logoutLoading, setLogoutLoading] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [selectedDate, setSelectedDate] = useState(() => jerusalemDateKey(new Date()));
  const [calendarView, setCalendarView] = useState('day');
  const [activeView, setActiveView] = useState('calendar');
  const [unreadNotifications, setUnreadNotifications] = useState(0);
  const [attendanceStatuses, setAttendanceStatuses] = useState({});
  const [dashboardRange, setDashboardRange] = useState('today');
  const [dashboardCustomFrom, setDashboardCustomFrom] = useState(() => jerusalemDateKey(new Date()));
  const [dashboardCustomThrough, setDashboardCustomThrough] = useState(() => jerusalemDateKey(new Date()));
  const [growthRequests, setGrowthRequests] = useState([]);
  const [waitlistRows, setWaitlistRows] = useState([]);
  const [unmetMatches, setUnmetMatches] = useState({});
  const [manualCancelledCandidates, setManualCancelledCandidates] = useState({});
  const [unmetMatchIndices, setUnmetMatchIndices] = useState({});
  const [growthOpportunities, setGrowthOpportunities] = useState([]);
  const [barberSmartFillRankings, setBarberSmartFillRankings] = useState({});
  const [growthLoading, setGrowthLoading] = useState(false);
  const [growthMessage, setGrowthMessage] = useState('');
  const [whatsappPreview, setWhatsappPreview] = useState({ customerName: '', phone: '', message: '' });
  const [recommendationActions, setRecommendationActions] = useState([]);
  const [recommendationNow, setRecommendationNow] = useState(() => new Date().toISOString());
  const [accountMenuOpen, setAccountMenuOpen] = useState(false);
  const [linkMessage, setLinkMessage] = useState('');
  const [customerManagementLink, setCustomerManagementLink] = useState('');
  const [managementLinkCopied, setManagementLinkCopied] = useState(false);
  const [cancellationNoticeHours, setCancellationNoticeHours] = useState('24');
  const [availabilityExceptions, setAvailabilityExceptions] = useState([]);
  const [forwardFeaturesAvailable, setForwardFeaturesAvailable] = useState(false);
  const [bookingPolicy, setBookingPolicy] = useState({ leadTimeMinutes: 0, advanceBookingDays: 90, bufferMinutes: 0, rescheduleNoticeHours: 24 });
  const [cancellationSettingsSaving, setCancellationSettingsSaving] = useState(false);
  const [cancellationSettingsMessage, setCancellationSettingsMessage] = useState('');
  const [editingServiceId, setEditingServiceId] = useState(null);
  const [serviceForm, setServiceForm] = useState({ name: '', description: '', duration: '30', price: '', defaultCapacity: '8' });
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
        const { data: sessionData } = await supabase.auth.getSession();
        const accessToken = sessionData.session?.access_token;
        const { data: { user }, error: authError } = accessToken
          ? await supabase.auth.getUser(accessToken)
          : await supabase.auth.getUser();
        if (!isCurrent()) return;
        if (authError || !user) {
          if (!user && (!authError || authError.name === 'AuthSessionMissingError')) {
            router.replace('/');
            return;
          }
          throw new Error('לא ניתן לאמת את ההתחברות. נסו שוב או התחברו מחדש.');
        }
        ownerId = user.id;
        if (isSecureStudioLumaDemoOwner(user)) {
          setDemoOwner(true);
          setBusiness({
            id: user.id,
            business_name: 'Studio Luma',
            slug: 'studio-luma-demo',
            address: null,
            city: 'Tel Aviv',
            customer_information: 'זהו עסק הדגמה. אין הזמנות אמיתיות או נתוני לקוחות אמיתיים.',
            weekly_hours: {
              '0': { is_open: true, start: '09:00', end: '18:00', intervals: [{ start: '09:00', end: '13:00' }, { start: '14:00', end: '18:00' }] },
              '1': { is_open: true, start: '09:00', end: '18:00' },
              '2': { is_open: true, start: '09:00', end: '18:00' },
              '3': { is_open: true, start: '09:00', end: '18:00' },
              '4': { is_open: true, start: '09:00', end: '18:00' },
              '5': { is_open: true, start: '09:00', end: '14:00' },
              '6': { is_open: false, start: '09:00', end: '18:00' },
            },
            cancellation_notice_hours: 24,
            business_type: 'barber',
          });
          setServices([
            { id: 'luma-womens-cut', profile_id: user.id, name: 'תספורת נשים', duration_minutes: 60, price: 180, is_active: true },
            { id: 'luma-mens-cut', profile_id: user.id, name: 'תספורת גברים', duration_minutes: 30, price: 90, is_active: true },
            { id: 'luma-blowdry', profile_id: user.id, name: 'פן ועיצוב שיער', duration_minutes: 45, price: 120, is_active: true },
            { id: 'luma-roots', profile_id: user.id, name: 'צבע שורשים', duration_minutes: 90, price: 260, is_active: true },
            { id: 'luma-full-color', profile_id: user.id, name: 'צבע מלא', duration_minutes: 120, price: 420, is_active: true },
            { id: 'luma-repair', profile_id: user.id, name: 'טיפול ושיקום שיער', duration_minutes: 60, price: 220, is_active: true },
          ]);
          setAppointments([]);
          setCustomers([]);
          setCancellationNoticeHours('24');
          setLoading(false);
          return;
        }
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
            .select('id, profile_id, name, description, duration_minutes, price, default_capacity, is_active')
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
        const [appointmentResult, serviceResult, customerResult, personalLockResult] = await Promise.all([
          supabase.from('appointments')
            .select('id, profile_id, service_id, customer_id, customer_name, customer_phone, start_time, end_time, status, cancelled_at, cancelled_by, cancellation_reason')
            .eq('profile_id', user.id).order('start_time', { ascending: true }),
          supabase.from('services')
            .select('id, profile_id, name, description, duration_minutes, price, default_capacity, is_active')
            .eq('profile_id', user.id).order('name'),
          supabase.from('customers')
            .select('id, profile_id, name, normalized_phone, created_at')
            .eq('profile_id', user.id).order('name'),
          supabase.from('personal_slot_locks')
            .select('id, profile_id, opportunity_id, start_at, end_at, reason, active, reopened_at, created_at')
            .eq('profile_id', user.id).eq('active', true).order('start_at'),
        ]);
        if (!isCurrent()) return;
        if (appointmentResult.error || serviceResult.error || customerResult.error || personalLockResult.error) {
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
        setPersonalLocks(personalLockResult.data || []);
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
        if (event === 'SIGNED_OUT') {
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
        const { data, error: slotsError } = await getSupabase().rpc('public_available_slots_safe', {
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
        const { data, error: slotsError } = await getSupabase().rpc('public_available_slots_safe', {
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
  const selectedLocks = personalLocks.filter(lock =>
    jerusalemDateKey(new Date(lock.start_at)) === selectedDate
  );

  async function unlockPersonalLock(lockId) {
    try {
      const { error } = await getSupabase().rpc('owner_unlock_personal_lock', { p_lock_id: lockId });
      if (error) throw error;
      setPersonalLocks(current=>current.filter(lock=>lock.id!==lockId));
      setGrowthMessage('זמן השימוש האישי שוחרר והיומן עודכן.');
    } catch {
      setGrowthMessage('לא ניתן לשחרר את נעילת הזמן כרגע.');
    }
  }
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
  useEffect(() => {
    if (!business?.id) return;
    let active = true;
    void (async () => {
      try {
        const supabase = getSupabase();
        const [exceptionsResult, policyResult] = await Promise.all([
          supabase.from('availability_exceptions').select('*').eq('profile_id', business.id).order('starts_on'),
          supabase.from('booking_policies').select('*').eq('profile_id', business.id).maybeSingle(),
        ]);
        if (!active) return;
        if (!exceptionsResult.error && !policyResult.error) {
          setForwardFeaturesAvailable(true);
          setAvailabilityExceptions(exceptionsResult.data || []);
          if (policyResult.data) setBookingPolicy({ leadTimeMinutes: policyResult.data.lead_time_minutes, advanceBookingDays: policyResult.data.advance_booking_days, bufferMinutes: policyResult.data.buffer_minutes, rescheduleNoticeHours: policyResult.data.reschedule_notice_hours });
        } else {
          setForwardFeaturesAvailable(false);
        }
      } catch {}
    })();
    return () => { active = false; };
  }, [business?.id]);

  useEffect(() => {
    if (!business?.id) return undefined;
    let active = true;
    void (async () => {
      setGrowthLoading(true);
      try {
        const supabase = getSupabase();
        const [requestsResult, waitlistResult, opportunitiesResult, actionsResult] = await Promise.all([
          supabase.rpc('growth_owner_list_requests'),
          supabase.rpc('owner_waitlist_list', { p_status: 'open', p_limit: 50 }),
          supabase.rpc('growth_owner_list_opportunities'),
          supabase.rpc('growth_owner_list_actions'),
        ]);
        if (!active) return;
        setRecommendationNow(new Date().toISOString());
        if (!requestsResult.error) setGrowthRequests(requestsResult.data || []);
        if (!waitlistResult.error) setWaitlistRows(waitlistResult.data || []);
        if (!opportunitiesResult.error) {
          const opportunities = opportunitiesResult.data || [];
          setGrowthOpportunities(opportunities);
          if (['barber','beauty'].includes(business?.business_type)) {
            const rpcName=business?.business_type==='beauty'?'beauty_smart_fill_rank_customers':'barber_smart_fill_rank_customers';
            void Promise.all(opportunities.map(async opportunity=>{
              const result=await supabase.rpc(rpcName,{p_opportunity_id:opportunity.opportunity_id});
              return [opportunity.opportunity_id,result.error?[]:(result.data||[])];
            })).then(entries=>setBarberSmartFillRankings(Object.fromEntries(entries))).catch(()=>{});
          }
        }
        if (!actionsResult.error) setRecommendationActions((actionsResult.data || []).map(action => ({
          opportunityId: action.opportunity_id,
          status: action.status,
          snoozedUntil: action.snoozed_until,
          updatedAt: action.updated_at,
        })));
      } catch {
        if (active) setGrowthMessage('לא ניתן לטעון נתוני Smart Fill כרגע.');
      } finally {
        if (active) setGrowthLoading(false);
      }
    })();
    return () => { active = false; };
  }, [business?.id, business?.business_type, attempt]);

  useEffect(() => {
    if (!business?.slug || !growthOpportunities.length) return undefined;
    let active = true;
    void (async () => {
      const supabase = getSupabase();
      const matches = {};
      await Promise.all(growthOpportunities.filter(opportunity => opportunity.opportunity_type === 'unmet_demand').map(async opportunity => {
        const request = growthRequests.find(item => item.status === 'open'
          && ((opportunity.service_id && item.service_id === opportunity.service_id)
            || (opportunity.session_id && item.session_id === opportunity.session_id)));
        if (!request || !opportunity.service_id) {
          matches[opportunity.opportunity_id] = { request: request || null, slots: [], error: 'no-request' };
          return;
        }
        const dates = (request.preferred_dates || []).filter(Boolean);
        for (let offset = 0; offset < 14 && dates.length < 14; offset += 1) {
          const date = shiftDateKey(todayDate, offset);
          if (date && !dates.includes(date)) dates.push(date);
        }
        const slotRows = [];
        for (const date of dates) {
          const { data, error } = await supabase.rpc('public_available_slots_safe', {
            p_slug: business.slug,
            p_service_id: opportunity.service_id,
            p_local_date: date,
          });
          if (!error && Array.isArray(data)) {
            for (const row of data) {
              slotRows.push({ date, start: row.local_label, end: row.local_label });
              if (slotRows.length >= 3) break;
            }
          }
          if (slotRows.length >= 3) break;
        }
        matches[opportunity.opportunity_id] = { request, slots: slotRows, error: slotRows.length ? '' : 'no-slot' };
      }));
      if (active) setUnmetMatches(matches);
    })();
    return () => { active = false; };
  }, [business?.slug, growthOpportunities, growthRequests, todayDate]);

  const bookingCustomerName = bookingCustomerMode === 'existing' ? bookingSelectedCustomer?.name : bookingNewName.trim();
  const bookingCustomerPhone = bookingCustomerMode === 'existing' ? bookingSelectedCustomer?.phone : bookingNewPhone.trim();
  const dashboardRangeKeys = (() => {
    if (dashboardRange === 'week') return [shiftDateKey(todayDate, -7), todayDate];
    if (dashboardRange === 'month') {
      const now = dateKeyAtNoon(todayDate);
      const first = new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth(),1));
      const last = new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth()+1,0));
      return [jerusalemDateKey(first),jerusalemDateKey(last)];
    }
    if (dashboardRange === 'previous-month') {
      const now = dateKeyAtNoon(todayDate);
      const first = new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth()-1,1));
      const last = new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth(),0));
      return [jerusalemDateKey(first),jerusalemDateKey(last)];
    }
    if (dashboardRange === 'custom') return [dashboardCustomFrom, dashboardCustomThrough];
    return [todayDate, todayDate];
  })();
  const dashboardAppointments = appointments.filter(appointment => {
    const date = jerusalemDateKey(new Date(appointment.start_time));
    return date >= dashboardRangeKeys[0] && date <= dashboardRangeKeys[1];
  });
  const dashboardScheduled = dashboardAppointments.filter(appointment => appointment.status === 'scheduled');
  const dashboardCompleted = dashboardAppointments.filter(appointment => appointment.status === 'completed');
  const dashboardCancelled = dashboardAppointments.filter(appointment => appointment.status === 'cancelled');
  const dashboardScheduledValue = dashboardScheduled.reduce((total, appointment) => {
    const price = Number(serviceById.get(appointment.service_id)?.price);
    return total + (Number.isFinite(price) && price >= 0 ? price : 0);
  }, 0);
  const dashboardCompletedValue = dashboardCompleted.reduce((total, appointment) => {
    const price = Number(serviceById.get(appointment.service_id)?.price);
    return total + (Number.isFinite(price) && price >= 0 ? price : 0);
  }, 0);
  const dashboardReturningCustomers = customerSummaries.filter(customer => customer.visits > 1).length;
  const dashboardNewCustomers = customerSummaries.filter(customer => {
    const created = jerusalemDateKey(new Date(customer.created_at));
    return created >= dashboardRangeKeys[0] && created <= dashboardRangeKeys[1];
  }).length;
  const smartGrowthAnalytics = calculateAnalytics({
    appointments,
    customers: customerSummaries,
    services,
    rangeFrom: dashboardRangeKeys[0],
    rangeThrough: dashboardRangeKeys[1],
  });
  async function updateRecommendationAction(recommendation, status) {
    const snoozedUntil = status === 'snoozed'
      ? new Date(new Date(recommendationNow).getTime() + 24 * 60 * 60 * 1000).toISOString()
      : null;
    try {
      await getSupabase().rpc('growth_owner_set_action', {
        p_opportunity_id: recommendation.opportunity_id,
        p_action_type: status,
        p_status: status,
        p_snoozed_until: snoozedUntil,
      });
    } catch {}
    setRecommendationActions((current) => {
      const opportunityId = recommendation.opportunity_id;
      const remaining = current.filter((item) => item.opportunityId !== opportunityId);
      return [...remaining, {
        opportunityId,
        status,
        snoozedUntil,
        updatedAt: new Date().toISOString(),
      }];
    });
  }

  const dashboardDueCustomers = customerSummaries.filter(customer => {
    if (!customer.lastAppointment) return false;
    const lastVisit = new Date(customer.lastAppointment);
    const dueThreshold = new Date(`${shiftDateKey(todayDate, -45)}T12:00:00Z`);
    return customer.completed > 0 && !Number.isNaN(lastVisit.getTime())
      && lastVisit < dueThreshold;
  }).length;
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

  async function loadBehavioralSmartFillRankings(opportunities) {
    if (!opportunities?.length) {
      setBarberSmartFillRankings({});
      return;
    }
    const supabase = getSupabase();
    const entries = await Promise.all(opportunities.map(async (opportunity) => {
      const rpcName=business?.business_type==='beauty'?'beauty_smart_fill_rank_customers':'barber_smart_fill_rank_customers';
      const { data, error } = await supabase.rpc(rpcName, {
        p_opportunity_id: opportunity.opportunity_id,
      });
      return [opportunity.opportunity_id, error ? [] : (data || [])];
    }));
    setBarberSmartFillRankings(Object.fromEntries(entries));
  }

  async function generateSmartFill() {
    setGrowthLoading(true);
    setGrowthMessage('');
    try {
      const supabase = getSupabase();
      const { data, error } = await supabase.rpc('growth_owner_generate_opportunities', {
        p_from: dashboardRangeKeys[0], p_through: dashboardRangeKeys[1],
      });
      if (error) throw error;
      const [requestsResult, waitlistResult, opportunitiesResult] = await Promise.all([
        supabase.rpc('growth_owner_list_requests'),
        supabase.rpc('owner_waitlist_list', { p_status: 'open', p_limit: 50 }),
        supabase.rpc('growth_owner_list_opportunities'),
      ]);
      setGrowthRequests(requestsResult.data || []);
      setWaitlistRows(waitlistResult.error ? [] : (waitlistResult.data || []));
      const opportunities = opportunitiesResult.data || [];
      setGrowthOpportunities(opportunities);
      if (['barber','beauty'].includes(business?.business_type)) await loadBehavioralSmartFillRankings(opportunities);
      setGrowthMessage(`זוהו ${Number(data)||0} הזדמנויות חדשות.`);
    } catch {
      setGrowthMessage('לא ניתן ליצור המלצות כרגע. בדקו שהבקשות והעותקים זמינים לעסק.');
    } finally {
      setGrowthLoading(false);
    }
  }

  async function markGrowthEvent(opportunityId, eventType) {
    try {
      await getSupabase().rpc('growth_owner_mark_event', { p_opportunity_id: opportunityId, p_event_type: eventType });
    } catch {}
  }

  async function decideCancelledSlot(opportunityId, decision, customerId = null) {
    setGrowthLoading(true);
    setGrowthMessage('');
    try {
      const { data, error } = await getSupabase().rpc('owner_decide_cancelled_slot', {
        p_opportunity_id: opportunityId,
        p_decision: decision,
        p_customer_id: customerId,
      });
      if (error) throw error;
      const result = Array.isArray(data) ? data[0] : data;
      if (!result?.decision_id) throw new Error('Decision not persisted');
      setGrowthMessage(decision === 'personal_lock'
        ? 'הזמן ננעל לשימוש אישי. הצעות פתוחות הוסרו.'
        : decision === 'automatic_refill'
          ? 'מילוי אוטומטי נבחר לשעה שהתפנתה.'
          : decision === 'manual_refill'
            ? 'בחירת לקוח ממומלץ נבחרה לשעה שהתפנתה.'
            : 'השעה נשארה פתוחה להזמנה רגילה.');
      await generateSmartFill();
    } catch (error) {
      setGrowthMessage(error?.message === 'Slot is locked for personal use'
        ? 'אין אפשרות להזמין את השעה המנעלת.'
        : 'לא ניתן לשמור את החלטת ביטול השעה כרגע.');
    } finally {
      setGrowthLoading(false);
    }
  }

  async function reopenCancelledSlot(opportunityId) {
    try {
      const { error } = await getSupabase().rpc('owner_reopen_cancelled_slot', { p_opportunity_id: opportunityId });
      if (error) throw error;
      setGrowthMessage('השעה נפתחה מחדש להזמנה.');
      await generateSmartFill();
    } catch {
      setGrowthMessage('לא ניתן לפתוח מחדש את השעה כרגע.');
    }
  }

  async function prepareWhatsApp(opportunity, customer) {
    const normalized = normalizeIsraeliPhone(customer?.phone || '');
    if (!normalized) {
      setGrowthMessage('אין מספר WhatsApp ישראלי מאומת עבור לקוח/ה זו.');
      return;
    }
    const service = opportunity.service_id ? serviceById.get(opportunity.service_id) : null;
    const message = buildBookingWhatsAppMessage({
      businessName: business?.business_name,
      customerName: customer?.name || '',
      serviceName: service?.name || '',
      dateLabel: opportunity.opportunity_date ? formatJerusalemDate(opportunity.opportunity_date, { weekday:'long', day:'numeric', month:'long' }) : '',
      timeLabel: opportunity.opportunity_start ? String(opportunity.opportunity_start).slice(0,5) : '',
      bookingUrl: publicBookingUrl(),
    });
    setWhatsappPreview({ customerName: customer?.name || '', phone: normalized, message });
    await markGrowthEvent(opportunity.opportunity_id, 'message_preview_prepared');
  }

  async function openWhatsAppPreview(opportunity) {
    const url = buildWhatsAppUrl(whatsappPreview.phone, whatsappPreview.message);
    if (!url) return;
    await markGrowthEvent(opportunity.opportunity_id, 'whatsapp_link_opened');
    window.open(url, '_blank', 'noopener,noreferrer');
  }

  async function createOfferLink(opportunity) {
    try {
      const bytes = crypto.getRandomValues(new Uint8Array(32));
      const token = Array.from(bytes, byte => byte.toString(16).padStart(2,'0')).join('');
      const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
      const tokenHash = Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2,'0')).join('');
      const request = growthRequests.find(item => item.status === 'open'
        && ((opportunity.service_id && item.service_id === opportunity.service_id)
          || (opportunity.session_id && item.session_id === opportunity.session_id)));
      if (!request) throw new Error('Consent waitlist request not found');
      const { data, error } = await getSupabase().rpc('owner_create_availability_offer', {
        p_waitlist_request_id: request.request_id,
        p_opportunity_id: opportunity.opportunity_id,
        p_token_hash: tokenHash,
        p_service_id: opportunity.service_id || null,
        p_session_id: opportunity.session_id || null,
        p_appointment_date: opportunity.opportunity_date || null,
        p_appointment_start: opportunity.opportunity_start || null,
        p_appointment_end: opportunity.opportunity_end || null,
        p_expires_at: offerExpiresAtIso(),
      });
      if (error || !data) throw error || new Error('Offer rejected');
      const offerUrl = `${window.location.origin}/offer/#${token}`;
      setGrowthMessage(`נוצר קישור הצעה לזמן מוגבל: ${offerUrl}`);
      await markGrowthEvent(opportunity.opportunity_id, 'booking_link_visited');
    } catch {
      setGrowthMessage('לא ניתן ליצור קישור הצעה כרגע.');
    }
  }

  function resetServiceForm() {
    setEditingServiceId(null);
    setServiceForm({ name: '', description: '', duration: '30', price: '', defaultCapacity: '8' });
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
      description: service.description || '',
      duration: String(service.duration_minutes ?? 30),
      price: String(service.price ?? ''),
      defaultCapacity: String(service.default_capacity ?? 8),
    });
    setServiceMessage('');
  }

  async function saveService(event) {
    event.preventDefault();
    if (!business || serviceSaving) return;

    const name = serviceForm.name.trim();
    const duration = Number(serviceForm.duration);
    const price = Number(serviceForm.price);
    const defaultCapacity = Number(serviceForm.defaultCapacity);
    if (!name || !Number.isInteger(duration) || duration <= 0 || !Number.isFinite(price) || price < 0
        || (business.business_type === 'trainer' && (!Number.isInteger(defaultCapacity) || defaultCapacity < 2 || defaultCapacity > 200
          || serviceForm.description.length > 500))) {
      setServiceMessage('בדקו את שם השירות, משך הטיפול והמחיר.');
      return;
    }

    setServiceSaving(true);
    setServiceMessage('');
    try {
      const supabase = getSupabase();
      const values = business.business_type === 'trainer'
        ? { name, description: serviceForm.description.trim() || null, duration_minutes: duration, price, default_capacity: defaultCapacity }
        : { name, duration_minutes: duration, price };
      if (editingServiceId) {
        const { data, error: updateError } = await supabase
          .from('services')
          .update(values)
          .eq('id', editingServiceId)
          .eq('profile_id', business.id)
          .select('id, profile_id, name, description, duration_minutes, price, default_capacity, is_active')
          .single();
        if (updateError) throw updateError;
        if (!data || data.profile_id !== business.id) throw new Error('לא ניתן לעדכן את השירות.');
        setServices(current => current.map(service => service.id === data.id ? data : service).sort((a, b) => a.name.localeCompare(b.name, 'he')));
        setServiceMessage('השירות עודכן.');
      } else {
        const { data, error: insertError } = await supabase
          .from('services')
          .insert({ profile_id: business.id, ...values })
          .select('id, profile_id, name, description, duration_minutes, price, default_capacity, is_active')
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

  async function saveWeeklyHours(weeklyHours) {
    if (!business) throw new Error('Business is unavailable.');
    const supabase = getSupabase();
    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user || user.id !== business.id) {
      throw new Error('Owner authentication is unavailable.');
    }

    const { data, error: updateError } = await supabase
      .from('profiles')
      .update({ weekly_hours: weeklyHours })
      .eq('id', user.id)
      .select('id, weekly_hours')
      .single();
    if (updateError || !data || data.id !== user.id) {
      throw new Error('Owner schedule update was rejected.');
    }
    setBusiness(current => current?.id === user.id
      ? { ...current, weekly_hours: data.weekly_hours }
      : current);
  }

  async function saveAvailabilityException(exception) {
    if (!business) throw new Error('Business unavailable');
    const supabase = getSupabase();
    const payload = { profile_id: business.id, ...exception };
    const { data, error } = await supabase.from('availability_exceptions').insert(payload).select('*').single();
    if (error) throw error;
    setAvailabilityExceptions((current) => [data, ...current]);
  }

  async function deleteAvailabilityException(id) {
    if (!business) throw new Error('Business unavailable');
    const supabase = getSupabase();
    const { error } = await supabase.from('availability_exceptions').delete().eq('id', id).eq('profile_id', business.id);
    if (error) throw error;
    setAvailabilityExceptions((current) => current.filter((item) => item.id !== id));
  }

  async function saveBookingPolicy(policy) {
    if (!business) throw new Error('Business unavailable');
    const supabase = getSupabase();
    const payload = {
      profile_id: business.id,
      lead_time_minutes: policy.leadTimeMinutes,
      advance_booking_days: policy.advanceBookingDays,
      buffer_minutes: policy.bufferMinutes,
      reschedule_notice_hours: policy.rescheduleNoticeHours,
    };
    const { data, error } = await supabase.from('booking_policies').upsert(payload, { onConflict: 'profile_id' }).select('*').single();
    if (error) throw error;
    setBookingPolicy({ leadTimeMinutes:data.lead_time_minutes, advanceBookingDays:data.advance_booking_days, bufferMinutes:data.buffer_minutes, rescheduleNoticeHours:data.reschedule_notice_hours });
  }

  async function saveAppearance(values) {
    if (!business) throw new Error('Business unavailable');
    const supabase = getSupabase();
    const payload = {
      profile_id: business.id,
      draft_template_id: values.draftTemplateId,
      template_id: values.templateId || values.draftTemplateId,
      accent_color: values.accentColor,
      logo_url: values.logoUrl || null,
      cover_url: values.coverUrl || null,
      gallery: values.galleryUrls || [],
      description: values.description || null,
      published_at: values.published ? new Date().toISOString() : null,
    };
    const { error } = await supabase.from('appearance_settings').upsert(payload, { onConflict:'profile_id' });
    if (error) throw error;
    const { error: profileError } = await supabase.from('profiles').update({
      accent_color: values.accentColor,
      logo_url: values.logoUrl || null,
      cover_url: values.coverUrl || null,
      business_description: values.description || null,
      google_review_url: values.googleReviewUrl || null,
      instagram_url: values.instagramUrl || null,
      facebook_url: values.facebookUrl || null,
    }).eq('id', business.id);
    if (profileError) throw profileError;
  }

  async function requestCustomerDataAction(type, details) {
    if (!business) throw new Error('Business unavailable');
    const supabase = getSupabase();
    const { error } = await supabase.from('data_requests').insert({ profile_id:business.id, request_type:type, details });
    if (error) throw error;
  }

  async function requestCustomerDataAction(type, details) {
    if (!business || !forwardFeaturesAvailable) throw new Error('Forward features unavailable');
    const supabase = getSupabase();
    const { error } = await supabase.from('data_requests').insert({ profile_id:business.id, request_type:type, details });
    if (error) throw error;
  }

  async function saveOnboardingProgress(progress) {
    if (!business) throw new Error('Business unavailable');
    const supabase = getSupabase();
    const payload = {
      profile_id: business.id,
      business_type_done: Boolean(progress.business_type_done),
      business_info_done: Boolean(progress.business_info_done),
      services_done: Boolean(progress.services_done),
      hours_done: Boolean(progress.hours_done),
      cancellation_done: Boolean(progress.cancellation_done),
      appearance_done: Boolean(progress.appearance_done),
      branding_done: Boolean(progress.branding_done),
      preview_done: Boolean(progress.preview_done),
      sharing_done: Boolean(progress.sharing_done),
      completed_at: Object.values(progress).filter(Boolean).length >= 8 ? new Date().toISOString() : null,
    };
    const { error } = await supabase.from('onboarding_progress').upsert(payload, { onConflict:'profile_id' });
    if (error) throw error;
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
        .select('id, profile_id, name, description, duration_minutes, price, default_capacity, is_active')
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

  useEffect(() => {
    if (!business?.id) return;
    window.queueMicrotask(() => {
      void getSupabase().rpc('notification_owner_list', { p_event_type:null, p_limit:200 }).then(({ data }) => {
        const rows = Array.isArray(data) ? data : [];
        setUnreadNotifications(rows.filter(row => row.is_read === false).length);
      }).catch(() => setUnreadNotifications(0));
      void getSupabase().from('attendance_confirmations').select('appointment_id,status,expires_at').then(({ data }) => {
        const statuses = {};
        for (const row of data || []) statuses[row.appointment_id] = row.status;
        setAttendanceStatuses(statuses);
      }).catch(() => setAttendanceStatuses({}));
    });
  }, [business?.id, activeView, attempt]);

  async function logout() {
    setLogoutLoading(true);
    setError('');
    try {
      const { data: sessionData } = await getSupabase().auth.getSession();
      const accessToken = sessionData.session?.access_token;
      if (accessToken && 'serviceWorker' in navigator) {
        try {
          const registration = await navigator.serviceWorker.ready;
          const pushSubscription = await registration.pushManager.getSubscription();
          if (pushSubscription) {
            await fetch('/api/push/session-cleanup', {
              method: 'POST',
              headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
              body: JSON.stringify({ endpoint: pushSubscription.endpoint }),
              cache: 'no-store',
            }).catch(() => {});
            await pushSubscription.unsubscribe();
          }
        } catch {}
      }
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
    { id: 'home', label: 'בית', glyph: '⌂' },
    { id: 'calendar', label: 'יומן', glyph: '▦' },
    { id: 'notifications', label: 'התראות', glyph: '◌' },
    { id: 'customers', label: 'לקוחות', glyph: '◉' },
    { id: 'smart-fill', label: 'Smart Fill', glyph: '✦' },
    { id: 'waitlist', label: 'רשימת המתנה', glyph: '◇' },
    { id: 'services', label: ['beauty','wellness'].includes(business?.business_type) ? 'טיפולים' : 'שירותים', glyph: '◷' },
    { id: 'business', label: 'העסק שלי', glyph: '⌂' },
  ];
  const greetingHour = Number(new Intl.DateTimeFormat('en-GB', {
    hour: '2-digit', hour12: false, timeZone: JERUSALEM_TIME_ZONE,
  }).format(new Date()));
  const greeting = greetingHour < 12 ? 'בוקר טוב' : greetingHour < 17 ? 'צהריים טובים' : 'ערב טוב';
  const formatCurrency = value => new Intl.NumberFormat('he-IL', {
    style: 'currency', currency: 'ILS', maximumFractionDigits: 0,
  }).format(value);

  const navigationItems = (mobile = false) => {
    const desktopItems=navigation;
    const mobileItems=[
      {id:'home',label:'בית',glyph:'⌂'},
      {id:'calendar',label:'יומן',glyph:'▦'},
      {id:'customers',label:'לקוחות',glyph:'◉'},
      {id:'notifications',label:'התראות',glyph:'◌'},
      {id:'more',label:'עוד',glyph:'⋯'},
    ];
    return (mobile?mobileItems:desktopItems).map(item=>(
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
  };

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
        {demoOwner && (
          <div role="note" className="mb-5 rounded-xl border border-[#d9c9b4] bg-[#f7efe3] px-4 py-3 text-sm font-medium text-[#5f4a3d]">
            <span className="ml-2 rounded-md bg-[#5a2439] px-2 py-1 text-xs font-bold text-white">DEMO</span>
            זהו ממשק עסק הדגמה. אין הזמנות אמיתיות, לקוחות אמיתיים או אפשרות לשמור שינויים.
          </div>
        )}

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
            <button type="button" aria-label="פתיחת מרכז ההתראות" onClick={() => setActiveView('notifications')} className="relative grid size-10 place-items-center rounded-full border border-[#dfcfc5] bg-[#fffdfa] text-lg text-[#6c3b49] shadow-sm" title="מרכז ההתראות">◌{unreadNotifications>0&&<span className="absolute -left-1 -top-1 grid min-h-5 min-w-5 place-items-center rounded-full bg-[#5a2439] px-1 text-[10px] font-bold text-white">{unreadNotifications}</span>}</button>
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
              {activeView === 'more' && (
                <section className="space-y-4">
                  <header><p className="text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">פעולות משניות</p><h2 className="mt-1 text-[25px] font-semibold text-[#4c2031]">עוד</h2></header>
                  <div className="grid grid-cols-2 gap-3">
                    {[['smart-fill','Smart Fill','✦'],['services',['beauty','wellness'].includes(business?.business_type)?'טיפולים':'שירותים','◷'],['waitlist','רשימת המתנה','◇'],['business','העסק שלי','⌂']].map(([id,label,glyph])=><button key={id} type="button" onClick={()=>setActiveView(id)} className="min-h-24 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><span className="block text-xl" aria-hidden="true">{glyph}</span><strong className="mt-3 block text-sm">{label}</strong></button>)}
                  </div>
                </section>
              )}
              {activeView === 'home' && (
                <section className="space-y-5">
                  <header><p className="text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">סקירה יומית</p><h2 className="mt-1 text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">הבית שלי</h2></header>
                  <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                    <button type="button" onClick={()=>setActiveView('calendar')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#806d70]">היום</p><p className="mt-2 text-2xl font-bold">{appointments.filter(a=>jerusalemDateKey(new Date(a.start_time))===todayDate&&a.status!=='cancelled').length}</p></button>
                    <button type="button" onClick={()=>setActiveView('notifications')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#806d70]">דורש טיפול</p><p className="mt-2 text-2xl font-bold">{unreadNotifications}</p></button>
                    <button type="button" onClick={()=>setActiveView('smart-fill')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#806d70]">Smart Fill</p><p className="mt-2 text-2xl font-bold">{growthOpportunities.filter(o=>o.opportunity_status!=='dismissed').length}</p></button>
                    <button type="button" onClick={()=>setActiveView('calendar')} className="rounded-xl border border-[#eadbd2] bg-[#fffdfa] p-4 text-right"><p className="text-xs text-[#806d70]">ביטולים</p><p className="mt-2 text-2xl font-bold">{dashboardCancelled.length}</p></button>
                  </div>
                  <section className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5"><h3 class="text-sm font-bold">התור הקרוב</h3>{dashboardAppointments.filter(a=>a.status==='scheduled').sort((a,b)=>new Date(a.start_time)-new Date(b.start_time))[0] ? (()=>{const next=dashboardAppointments.filter(a=>a.status==='scheduled').sort((a,b)=>new Date(a.start_time)-new Date(b.start_time))[0];return <button type="button" onClick={()=>setActiveView('calendar')} className="mt-3 w-full rounded-xl border border-[#eadbd2] p-4 text-right"><p className="text-sm font-bold">{next.customer_name}</p><p className="mt-1 text-xs text-[#806d70]">{formatJerusalemTime(next.start_time)} · {serviceById.get(next.service_id)?.name||'שירות'}</p></button>})():<p className="mt-2 text-xs text-[#806d70]">אין תור קרוב במיקוד הנוכחי.</p>}</section>
                </section>
              )}
              {activeView === 'calendar' && (
                <div className="space-y-6">
                  <section aria-label="סיכום העסק" className="space-y-3">
                    <div className="flex flex-wrap items-center gap-2">
                      {[['today','היום'],['week','שבוע'],['month','חודש'],['previous-month','חודש קודם'],['custom','מותאם']].map(([key,label]) => (
                        <button key={key} type="button" aria-pressed={dashboardRange===key} onClick={() => setDashboardRange(key)} className={`rounded-lg border px-3 py-2 text-xs ${dashboardRange===key?'border-[#5a2439] bg-[#5a2439] text-white':'border-[#dfcfc5] bg-white text-[#704454]'}`}>{label}</button>
                      ))}
                      {dashboardRange==='custom' && <div className="flex gap-2">
                        <input type="date" aria-label="מתאריך" value={dashboardCustomFrom} onChange={event=>setDashboardCustomFrom(event.target.value)} className="rounded-lg border border-[#dfcfc5] px-2 py-2 text-xs" />
                        <input type="date" aria-label="עד תאריך" value={dashboardCustomThrough} onChange={event=>setDashboardCustomThrough(event.target.value)} className="rounded-lg border border-[#dfcfc5] px-2 py-2 text-xs" />
                      </div>}
                    </div>
                    <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                      <button type="button" onClick={() => setSelectedDate(todayDate)} className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 text-right"><p className="text-xs text-[#8b7475]">סה״כ הזמנות</p><p className="mt-2 text-3xl font-semibold text-[#562237]">{dashboardAppointments.length}</p></button>
                      <button type="button" onClick={() => setActiveView('calendar')} className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 text-right"><p className="text-xs text-[#8b7475]">הושלמו</p><p className="mt-2 text-3xl font-semibold text-[#567052]">{dashboardCompleted.length}</p></button>
                      <button type="button" onClick={() => setActiveView('smart-fill')} className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 text-right"><p className="text-xs text-[#8b7475]">ביטולים</p><p className="mt-2 text-3xl font-semibold text-[#8a6a66]">{dashboardCancelled.length}</p></button>
                      <button type="button" onClick={() => setActiveView('customers')} className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 text-right"><p className="text-xs text-[#8b7475]">לקוחות חוזרים</p><p className="mt-2 text-3xl font-semibold text-[#704454]">{dashboardReturningCustomers}</p></button>
                    </div>
                    <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                      <div className="rounded-xl border border-[#eadbd2] bg-white p-3"><p className="text-[11px] text-[#8b7475]">אי-הגעה</p><p className="mt-1 text-lg font-semibold">{smartGrowthAnalytics.noShows}</p></div>
                      <div className="rounded-xl border border-[#eadbd2] bg-white p-3"><p className="text-[11px] text-[#8b7475]">שעה עמוסה</p><p className="mt-1 text-lg font-semibold">{smartGrowthAnalytics.busiestHour ? `${String(smartGrowthAnalytics.busiestHour[0]).padStart(2,'0')}:00` : 'אין נתונים'}</p></div>
                      <div className="rounded-xl border border-[#eadbd2] bg-white p-3"><p className="text-[11px] text-[#8b7475]">שווי מתוזמן</p><p className="mt-1 text-lg font-semibold text-[#6a4a3a]">{formatCurrency(dashboardScheduledValue)}</p></div>
                      <div className="rounded-xl border border-[#eadbd2] bg-white p-3"><p className="text-[11px] text-[#8b7475]">שווי שירותים הושלמו</p><p className="mt-1 text-lg font-semibold text-[#567052]">{formatCurrency(dashboardCompletedValue)}</p></div>
                      <button type="button" onClick={() => setActiveView('customers')} className="rounded-xl border border-[#eadbd2] bg-white p-3 text-right"><p className="text-[11px] text-[#8b7475]">לקוחות חדשים</p><p className="mt-1 text-lg font-semibold">{dashboardNewCustomers}</p></button>
                      <button type="button" onClick={() => setActiveView('customers')} className="rounded-xl border border-[#eadbd2] bg-white p-3 text-right"><p className="text-[11px] text-[#8b7475]">צפויים לביקור חוזר</p><p className="mt-1 text-lg font-semibold">{dashboardDueCustomers}</p></button>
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
                    <div className="flex items-center justify-between gap-2 px-3 pt-3 sm:px-5">
                      <span className="text-[10px] font-semibold text-[#987d72]">תצוגת יומן</span>
                      <div className="flex gap-1">
                        <button type="button" aria-pressed={calendarView==='day'} onClick={()=>setCalendarView('day')} className={`min-h-10 rounded-lg px-3 text-xs font-semibold ${calendarView==='day'?'bg-[#315145] text-white':'border border-[#dfcfc5] bg-white text-[#315145]'}`}>יום</button>
                        <button type="button" aria-pressed={calendarView==='week'} onClick={()=>setCalendarView('week')} className={`min-h-10 rounded-lg px-3 text-xs font-semibold ${calendarView==='week'?'bg-[#315145] text-white':'border border-[#dfcfc5] bg-white text-[#315145]'}`}>שבוע</button>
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

                  {calendarView==='week' && <section className="grid gap-2 lg:grid-cols-7">
                    {weekDays.map(date=>{
                      const dayAppointments=appointments.filter(appointment=>jerusalemDateKey(new Date(appointment.start_time))===date);
                      const dayLocks=personalLocks.filter(lock=>jerusalemDateKey(new Date(lock.start_at))===date);
                      return <button type="button" key={date} onClick={()=>{setSelectedDate(date);setCalendarView('day')}} className={`min-h-32 rounded-xl border p-3 text-right ${date===selectedDate?'border-[#5a2439] bg-[#fbf7f4]':'border-[#eadbd2] bg-[#fffdfa]'}`}>
                        <p className="text-xs font-bold">{formatJerusalemDate(date,{weekday:'short',day:'numeric',month:'numeric'})}</p>
                        <p className="mt-2 text-2xl font-semibold">{dayAppointments.length}</p>
                        <p className="mt-1 text-[10px] text-[#806d70]">תורים</p>
                        {dayLocks.length>0&&<p className="mt-2 rounded-full bg-[#eaded7] px-2 py-1 text-[10px] font-semibold text-[#72513f]">זמן אישי נעול: {dayLocks.length}</p>}
                      </button>;
                    })}
                  </section>}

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

                    {selectedAppointments.length === 0 && selectedLocks.length === 0 ? (
                      <div className="rounded-2xl border border-dashed border-[#d9c8bd] bg-[#fffdfa]/70 px-5 py-12 text-center">
                        <span className="mx-auto grid size-12 place-items-center rounded-full bg-[#f3e8e1] text-xl text-[#815461]" aria-hidden="true">◷</span>
                        <h3 className="mt-4 text-sm font-semibold text-[#5a3441]">אין תורים להצגה ביום הזה</h3>
                        <p className="mt-1 text-xs text-[#927d7e]">בחרו יום אחר ביומן או שתפו את הקישור להזמנות</p>
                      </div>
                    ) : (
                      <ol className="relative space-y-3 before:absolute before:bottom-5 before:right-[43px] before:top-5 before:w-px before:bg-[#e5d6cc] sm:before:right-[51px]">
                        {selectedLocks.map(lock => (
                          <li key={lock.id} className="relative flex gap-3 sm:gap-4">
                            <div className="w-[74px] shrink-0 pt-4 text-left sm:w-[88px]">
                              <p className="text-sm font-semibold tabular-nums text-[#603649]">{formatJerusalemTime(lock.start_at)}</p>
                              <p className="mt-1 text-[10px] tabular-nums text-[#a18d8b]">{formatJerusalemTime(lock.end_at)}</p>
                            </div>
                            <span className="z-10 mt-[19px] grid size-3 shrink-0 place-items-center rounded-full border-2 border-[#f7f2ee] bg-[#9b6f63]" aria-hidden="true" />
                            <article className="min-w-0 flex-1 rounded-2xl border border-[#ccb8ad] bg-[#fbf7f4] p-4 shadow-[0_7px_20px_rgba(72,37,47,0.045)] sm:p-5">
                              <div className="flex flex-wrap items-start justify-between gap-2">
                                <div>
                                  <h3 className="text-sm font-semibold text-[#5a3441] sm:text-base">זמן אישי - נעול</h3>
                                  <p className="mt-1 text-xs text-[#806c6e]">השעה אינה זמינה ללקוחות.</p>
                                </div>
                                <button type="button" onClick={()=>void unlockPersonalLock(lock.id)} className="min-h-10 rounded-lg border border-[#b8c8b6] bg-white px-3 py-2 text-xs font-semibold text-[#315145]">שחרור נעילה</button>
                              </div>
                            </article>
                          </li>
                        ))}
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
                                    {appointment.status === 'scheduled' && attendanceStatuses[appointment.id] === 'confirmed'
                                      ? 'נוכחות אושרה'
                                      : appointment.status === 'scheduled' && attendanceStatuses[appointment.id] === 'awaiting_confirmation'
                                        ? 'ממתין לאישור נוכחות'
                                        : status.label}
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
                  <CustomerMigrationPanel profileId={business.id} services={services.map(service=>({id:service.id,name:service.name,is_active:service.is_active}))} />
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

                      {forwardFeaturesAvailable && (
                        <div className="grid gap-2 rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 sm:grid-cols-[1fr_auto_auto]">
                          <p className="text-xs leading-6 text-[#806d70]">בקשות נתונים מבוקרות; מחיקה אינה מוחקת תורים היסטוריים באופן אוטומטי.</p>
                          <button type="button" onClick={() => void requestCustomerDataAction('export', 'Owner requested customer data export')} className="min-h-11 rounded-xl border border-[#d9c8bd] px-3 py-2 text-xs font-bold">בקשת ייצוא</button>
                          <button type="button" onClick={() => void requestCustomerDataAction('deletion', 'Owner requested customer deletion review')} className="min-h-11 rounded-xl border border-red-200 px-3 py-2 text-xs font-bold text-red-700">בקשת מחיקה</button>
                        </div>
                      )}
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
                        <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#9d7d6d]">ממלאים הזדמנויות אמיתיות</p>
                        <h2 className="text-[25px] font-semibold text-[#4c2031]">Smart Fill</h2>
                      </div>
                      <button type="button" disabled={growthLoading} onClick={generateSmartFill} className="rounded-xl bg-[#5a2439] px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">זיהוי הזדמנויות</button>
                    </div>
                  </div>
                  <div className="space-y-5 p-5 sm:p-7">
                    {growthMessage && <p role="status" className="rounded-xl border border-[#d9dfd4] bg-[#f4f8f2] p-3 text-sm text-[#385a49]">{growthMessage}</p>}
                    <div className="grid gap-3 md:grid-cols-3">
                      <div className="rounded-xl border border-[#eee1d9] p-4"><p className="text-xs text-[#8b7475]">בקשות שלא מולאו</p><p className="mt-2 text-3xl font-semibold">{growthRequests.filter(request => request.status==='open').length}</p></div>
                      <div className="rounded-xl border border-[#eee1d9] p-4"><p className="text-xs text-[#8b7475]">המלצות פתוחות</p><p className="mt-2 text-3xl font-semibold">{growthOpportunities.filter(opportunity => opportunity.opportunity_status !== 'dismissed').length}</p></div>
                      <div className="rounded-xl border border-[#eee1d9] p-4"><p className="text-xs text-[#8b7475]">ערך משוער זמין</p><p className="mt-2 text-2xl font-semibold">{formatCurrency(growthOpportunities.reduce((total, opportunity)=>total+Number(opportunity.estimated_value||0),0))}</p></div>
                    </div>
                    <section className="space-y-3">
                      <h3 className="text-sm font-semibold">מפת תפוסה שבועית</h3>
                      <div className="grid grid-cols-7 gap-2" aria-label="מפת תפוסה שבועית">
                        {Object.entries(smartGrowthAnalytics.dailyDemand).length === 0
                          ? ['ראשון','שני','שלישי','רביעי','חמישי','שישי','שבת'].map(day => <div key={day} className="rounded-lg border border-[#eee1d9] bg-[#faf6f2] p-2 text-center text-xs"><p>{day}</p><p className="mt-2 text-[#806d70]">אין נתונים</p></div>)
                          : ['ראשון','שני','שלישי','רביעי','חמישי','שישי','שבת'].map(day => {
                              const englishMap = { 'ראשון':'Sun','שני':'Mon','שלישי':'Tue','רביעי':'Wed','חמישי':'Thu','שישי':'Fri','שבת':'Sat' };
                              const count = smartGrowthAnalytics.dailyDemand[englishMap[day]] || 0;
                              const intensity = count >= 8 ? 'bg-[#315145] text-white' : count >= 4 ? 'bg-[#d7e2d4] text-[#315145]' : 'bg-[#f4eee7] text-[#806d70]';
                              return <div key={day} className={`rounded-lg p-2 text-center text-xs ${intensity}`}><p>{day}</p><p className="mt-2 font-bold">{count}</p></div>;
                            })}
                      </div>
                    </section>
                    <section className="space-y-3">
                      <h3 className="text-sm font-semibold">הזדמנויות</h3>
                      {growthLoading ? <p role="status" className="text-sm text-[#806d70]">טוען המלצות...</p> : growthOpportunities.filter(opportunity => {
                        const action = recommendationActions.find(item => item.opportunityId === opportunity.opportunity_id);
                        if (!action) return true;
                        if (action.status === 'dismissed' || action.status === 'completed') return false;
                        if (action.status === 'snoozed' && action.snoozedUntil && new Date(action.snoozedUntil).getTime() > new Date(recommendationNow).getTime()) return false;
                        return true;
                      }).length===0 ? (
                        <p className="rounded-xl border border-dashed border-[#d9c8bd] p-5 text-sm text-[#806d70]">אין כרגע המלצות. אפשר ליצור הזדמנויות לאחר ביטול או בקשת לקוח שלא מולאה.</p>
                      ) : growthOpportunities.filter(opportunity => {
                        const action = recommendationActions.find(item => item.opportunityId === opportunity.opportunity_id);
                        if (!action) return true;
                        if (action.status === 'dismissed' || action.status === 'completed') return false;
                        if (action.status === 'snoozed' && action.snoozedUntil && new Date(action.snoozedUntil).getTime() > new Date(recommendationNow).getTime()) return false;
                        return true;
                      }).filter((opportunity, index, visible) => {
                        if (opportunity.opportunity_type === 'cancelled_slot') {
                          const key = `${opportunity.service_id}-${opportunity.opportunity_date}-${opportunity.opportunity_start}`;
                          return visible.findIndex(item => item.opportunity_type === 'cancelled_slot'
                            && `${item.service_id}-${item.opportunity_date}-${item.opportunity_start}` === key) === index;
                        }
                        if (opportunity.opportunity_type === 'unmet_demand') {
                          const request = growthRequests.find(item => item.status === 'open'
                            && ((opportunity.service_id && item.service_id === opportunity.service_id)
                              || (opportunity.session_id && item.session_id === opportunity.session_id)));
                          return !request || visible.findIndex(item => {
                            if (item.opportunity_type !== 'unmet_demand') return false;
                            const itemRequest = growthRequests.find(candidate => candidate.status === 'open'
                              && ((item.service_id && candidate.service_id === item.service_id)
                                || (item.session_id && candidate.session_id === item.session_id)));
                            return itemRequest?.request_id === request.request_id;
                          }) === index;
                        }
                        return true;
                      }).slice(0,30).map(opportunity => {
                        const service = opportunity.service_id ? serviceById.get(opportunity.service_id) : null;
                        const rankings = ['barber','beauty'].includes(business?.business_type)
                          ? (barberSmartFillRankings[opportunity.opportunity_id] || [])
                          : [];
                        if (opportunity.opportunity_type === 'cancelled_slot') {
                          const firstRanking = rankings.find(ranking => ranking.communication_consent === true) || rankings[0];
                          const firstCustomer = firstRanking ? customerSummaries.find(customer => customer.id === firstRanking.customer_id) : null;
                          const manual = Boolean(manualCancelledCandidates[opportunity.opportunity_id]);
                          return (
                            <article key={opportunity.opportunity_id} className="rounded-xl border border-[#e4d8d0] p-4">
                              <p className="text-xs font-semibold text-[#704454]">מקום שהתפנה</p>
                              <h4 className="mt-1 text-sm font-semibold">{service?.name || 'שירות'} · {opportunity.opportunity_date ? formatJerusalemDate(opportunity.opportunity_date,{weekday:'long',day:'numeric',month:'long'}) : 'מועד חדש'} · {String(opportunity.opportunity_start || '').slice(0,5)}</h4>
                              {firstCustomer && firstRanking ? (
                                <div className="mt-3 rounded-lg bg-[#f8f3ef] p-3">
                                  <p className="text-sm font-semibold text-[#4c2031]">המלצה: {firstCustomer.name}</p>
                                  <p className="mt-1 text-xs leading-5 text-[#806c6e]">{Number(firstRanking.service_preference_score) >= 20
                                    ? 'טיפלה בשירות זה בעבר והשעה מתאימה להעדפותיה.'
                                    : Number(firstRanking.preferred_weekday_score) >= 20
                                      ? 'מועד זה תואם לדפוס הביקורים הקבוע שלה.'
                                      : 'הלקוחה נמצאת בין המתאימות ביותר לשעה זו.'}</p>
                                </div>
                              ) : <p className="mt-3 rounded-lg bg-[#f8f3ef] p-3 text-xs text-[#806c6e]">אין כרגע לקוח מורשה ומותאם לשעה זו.</p>}
                              <div className="mt-3 flex flex-wrap gap-2">
                                <button type="button" disabled={!firstCustomer || firstRanking?.communication_consent !== true} onClick={() => void decideCancelledSlot(opportunity.opportunity_id,'automatic_refill')} className="min-h-11 rounded-lg bg-[#315145] px-3 py-2 text-xs font-semibold text-white disabled:opacity-50">מילוי אוטומטי</button>
                                <button type="button" onClick={() => setManualCancelledCandidates(current => ({...current,[opportunity.opportunity_id]:true}))} className="min-h-11 rounded-lg border border-[#b8c8b6] px-3 py-2 text-xs font-medium text-[#315145]">מילוי ידני</button>
                                <button type="button" onClick={() => void decideCancelledSlot(opportunity.opportunity_id,'regular_booking')} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-medium text-[#704454]">השאר פנוי להזמנה</button>
                                <button type="button" onClick={() => void decideCancelledSlot(opportunity.opportunity_id,'personal_lock')} className="min-h-11 rounded-lg border border-[#b57668] px-3 py-2 text-xs font-medium text-[#7d433f]">נעילת השעה</button>
                              </div>
                              {manual && <div className="mt-3 space-y-2" aria-label="מועמדים נוספים למילוי ידני">
                                {rankings.slice(1).map(ranking => {
                                  const customer = customerSummaries.find(item => item.id === ranking.customer_id);
                                  if (!customer) return null;
                                  return <button key={ranking.customer_id} type="button" disabled={ranking.communication_consent !== true} onClick={() => void decideCancelledSlot(opportunity.opportunity_id,'manual_refill',customer.id)} className="min-h-11 w-full rounded-lg border border-[#dfcfc5] bg-white px-3 py-2 text-right text-xs font-medium text-[#704454] disabled:opacity-50">{customer.name}{ranking.communication_consent !== true ? ' · ללא אישור תקשורת' : ''}</button>;
                                })}
                                {rankings.length <= 1 && <p className="text-xs text-[#806c6e]">אין מועמדים נוספים.</p>}
                              </div>}
                            </article>
                          );
                        }
                        if (opportunity.opportunity_type === 'unmet_demand') {
                          const match = unmetMatches[opportunity.opportunity_id];
                          const request = match?.request;
                          const waitlist = request ? waitlistRows.find(row => row.request_id === request.request_id) : null;
                          const consent = waitlist?.offer_consent === true;
                          const selectedIndex = unmetMatchIndices[opportunity.opportunity_id] || 0;
                          const slot = match?.slots?.[selectedIndex] || null;
                          const canOffer = Boolean(request && consent && slot);
                          const offerOpportunity = slot ? {...opportunity,opportunity_date:slot.date,opportunity_start:slot.start,opportunity_end: (() => {
                            const parts = slot.start.split(':').map(Number); const endMinutes = parts[0]*60+parts[1]+Number(service?.duration_minutes||30); return `${String(Math.floor(endMinutes/60)).padStart(2,'0')}:${String(endMinutes%60).padStart(2,'0')}`;
                          })()} : opportunity;
                          return (
                            <article key={opportunity.opportunity_id} className="rounded-xl border border-[#e4d8d0] p-4">
                              <p className="text-xs font-semibold text-[#704454]">ביקוש לקוח שלא מולא</p>
                              {request ? <>
                                <h4 className="mt-1 text-sm font-semibold">{request.customer_name} · {service?.name || 'שירות מבוקש'}</h4>
                                {slot ? <p className="mt-2 rounded-lg bg-[#f8f3ef] p-3 text-sm font-semibold text-[#4c2031]">תור מתאים: {formatJerusalemDate(slot.date,{weekday:'long',day:'numeric',month:'long'})} · {slot.start}</p>
                                  : <p className="mt-2 rounded-lg bg-[#f8f3ef] p-3 text-xs text-[#806c6e]">{match?.error === 'no-request' ? 'לא נמצאה בקשת לקוח פתוחה לשירות זה.' : 'אין כרגע תור פנוי שמתאים לבקשה.'}</p>}
                                {!consent && <p className="mt-2 text-xs text-[#843e47]">הלקוח לא אישר הצעת תור, ולכן השליחה אינה זמינה.</p>}
                                <div className="mt-3 flex flex-wrap gap-2">
                                  <button type="button" disabled={!canOffer} onClick={() => void createOfferLink(offerOpportunity)} className="min-h-11 rounded-lg bg-[#315145] px-3 py-2 text-xs font-semibold text-white disabled:opacity-50">שליחת הצעה</button>
                                  <button type="button" disabled={!match?.slots?.length || match.slots.length < 2} onClick={() => setUnmetMatchIndices(current => ({...current,[opportunity.opportunity_id]:((current[opportunity.opportunity_id]||0)+1)%match.slots.length}))} className="min-h-11 rounded-lg border border-[#dfcfc5] px-3 py-2 text-xs font-medium text-[#704454] disabled:opacity-50">בחירת זמן אחר</button>
                                  <button type="button" onClick={() => void updateRecommendationAction(opportunity,'snoozed')} className="min-h-11 rounded-lg border border-[#cdbdad] px-3 py-2 text-xs font-medium text-[#704454]">השאר ברשימת המתנה</button>
                                </div>
                              </> : <p className="mt-2 text-xs text-[#806c6e]">לא נמצאה בקשת לקוח פתוחה עבור השירות הזה.</p>}
                            </article>
                          );
                        }
                        return null;
                      })}
                    </section>
                    <section className="rounded-xl border border-[#e9ddd6] bg-[#faf6f2] p-4">
                      <h3 className="text-sm font-semibold">היסטוריית פעולות</h3>
                      {recommendationActions.length === 0 ? <p className="mt-2 text-xs text-[#806d70]">טרם נרשמו פעולות על המלצות.</p> : (
                        <ul className="mt-2 space-y-2">
                          {recommendationActions.slice(0,8).map(action => <li key={`${action.opportunityId}-${action.updatedAt}`} className="rounded-lg bg-white px-3 py-2 text-xs"><span className="font-semibold">{action.status==='completed'?'הושלם':action.status==='dismissed'?'הושמט':action.status==='snoozed'?'נדחה זמנית':'פתוח'}</span><span className="mr-2 text-[#806d70]">{action.updatedAt ? formatJerusalemDate(jerusalemDateKey(new Date(action.updatedAt)),{day:'numeric',month:'short'}) : ''}</span></li>)}
                        </ul>
                      )}
                    </section>
                    {whatsappPreview.message && (
                      <section className="rounded-xl border border-[#bfd0c2] bg-[#f4f8f2] p-4">
                        <h3 className="text-sm font-semibold">תצוגת הודעת WhatsApp</h3>
                        <p className="mt-1 text-xs text-[#687770]">ההודעה נפתחת ידנית בלבד; המערכת אינה מדווחת על משלוח.</p>
                        <label className="mt-3 block text-xs">הודעה לעריכה<textarea value={whatsappPreview.message} onChange={event=>setWhatsappPreview(current=>({...current,message:event.target.value}))} className="mt-1 min-h-28 w-full rounded-lg border border-[#cbd6cc] bg-white p-3 text-sm" /></label>
                        {growthOpportunities[0] && <button type="button" onClick={()=>openWhatsAppPreview(growthOpportunities[0])} className="mt-3 rounded-lg bg-[#315145] px-4 py-2.5 text-sm font-semibold text-white">פתיחת WhatsApp ידנית</button>}
                      </section>
                    )}
                  </div>
                </section>
              )}

              {activeView === 'services' && (
                <section className="space-y-5">
                  <header className="flex flex-wrap items-end justify-between gap-3">
                    <div>
                      <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">{['beauty','wellness'].includes(business?.business_type) ? 'הטיפולים והתמחור שלך' : 'השירותים והתמחור שלך'}</p>
                      <h2 className="text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">{['beauty','wellness'].includes(business?.business_type) ? 'טיפולים' : 'שירותים'}</h2>
                    </div>
                    <button type="button" onClick={openNewServiceForm} className="shrink-0 rounded-xl bg-[#5a2439] px-5 py-3 text-sm font-semibold text-white shadow-[0_7px_20px_rgba(90,36,57,0.25)] transition hover:bg-[#6b2d44]">＋ שירות חדש</button>
                  </header>

                  <form ref={serviceFormRef} onSubmit={saveService} className="space-y-4 rounded-2xl border border-[#eadbd2] bg-[#fffdfa]/95 p-4 shadow-[0_7px_20px_rgba(72,37,47,0.045)] sm:p-5">
                    <div className="flex items-center justify-between gap-3">
                      <div>
                        <h3 className="text-sm font-semibold text-[#573443]">{editingServiceId ? (['beauty','wellness'].includes(business?.business_type) ? 'עריכת טיפול' : 'עריכת שירות') : (['beauty','wellness'].includes(business?.business_type) ? 'הוספת טיפול' : 'הוספת שירות')}</h3>
                        <p className="mt-1 text-xs leading-5 text-[#8b777a]">{['beauty','wellness'].includes(business?.business_type) ? 'שם הטיפול, משך הטיפול והמחיר מופיעים בעמוד ההזמנות לאחר שמירה.' : business?.business_type === 'trainer' ? 'שם סוג האימון, תיאור, משך, מחיר וקיבולת ברירת מחדל לניהול סדרות ומפגשים.' : 'שם השירות, משך התור והמחיר מופיעים בעמוד ההזמנות לאחר שמירה.'}</p>
                      </div>
                      {editingServiceId && <button type="button" onClick={resetServiceForm} className="text-xs text-[#8b6e70] underline underline-offset-4">ביטול עריכה</button>}
                    </div>
                    <div className="grid gap-3 sm:grid-cols-3">
                      <label className="space-y-1.5 sm:col-span-3">
                        <span className="block text-xs font-medium text-[#6e595d]">{['beauty','wellness'].includes(business?.business_type) ? 'שם הטיפול' : 'שם השירות'}</span>
                        <input ref={serviceNameInputRef} required maxLength={80} value={serviceForm.name} aria-describedby="service-name-help" onChange={event => setServiceForm(current => ({ ...current, name: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="לדוגמה: תספורת ועיצוב" />
                        <span id="service-name-help" className="block text-[11px] text-[#9a8076]">השם הלקוחות יראו בעמוד ההזמנה.</span>
                      </label>
                      {business?.business_type === 'trainer' && <label className="space-y-1.5 sm:col-span-3">
                        <span className="block text-xs font-medium text-[#6e595d]">תיאור סוג האימון</span>
                        <textarea maxLength={500} value={serviceForm.description} onChange={event => setServiceForm(current => ({ ...current, description: event.target.value }))} className="min-h-20 w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="לדוגמה: אימון כוח פונקציונלי לכל הרמות" />
                      </label>}
                      <label className="space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">משך בדקות</span>
                        <input required type="number" inputMode="numeric" min="1" step="1" value={serviceForm.duration} aria-describedby="service-duration-help" onChange={event => setServiceForm(current => ({ ...current, duration: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                        <span id="service-duration-help" className="block text-[11px] text-[#9a8076]">זמן שירות בדקות.</span>
                      </label>
                      <label className="space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">מחיר בש״ח</span>
                        <input required type="number" inputMode="decimal" min="0" step="0.01" value={serviceForm.price} aria-describedby="service-price-help" onChange={event => setServiceForm(current => ({ ...current, price: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" placeholder="0" />
                        <span id="service-price-help" className="block text-[11px] text-[#9a8076]">מחיר בש״ח.</span>
                      </label>
                      {business?.business_type === 'trainer' && <label className="space-y-1.5">
                        <span className="block text-xs font-medium text-[#6e595d]">קיבולת ברירת מחדל</span>
                        <input required type="number" inputMode="numeric" min="2" max="200" step="1" value={serviceForm.defaultCapacity} onChange={event => setServiceForm(current => ({ ...current, defaultCapacity: event.target.value }))} className="w-full rounded-xl border border-[#e3d5cd] bg-white px-3 py-3 text-sm text-[#4b2733] outline-none transition focus:border-[#9e7480] focus:ring-2 focus:ring-[#ead8dd]" />
                      </label>}
                      <div className="flex items-end">
                        <button type="submit" disabled={serviceSaving} className="w-full rounded-xl bg-[#5a2439] px-4 py-3 text-sm font-semibold text-white transition hover:bg-[#6b2d44] disabled:cursor-wait disabled:opacity-60">{serviceSaving ? 'שומר...' : editingServiceId ? 'שמירת שינויים' : 'הוספת שירות'}</button>
                      </div>
                    </div>
                    {serviceMessage && <p role={/עודכן|נוסף/.test(serviceMessage) ? 'status' : 'alert'} className={`rounded-lg px-3 py-2 text-xs ${/עודכן|נוסף/.test(serviceMessage) ? 'bg-[#edf2e9] text-[#48634b]' : 'border border-[#e7c8c3] bg-[#fff5f2] text-[#843e47]'}`}>{serviceMessage}</p>}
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

              {activeView === 'waitlist' && (
                <WaitlistAndReadiness onNavigate={(view) => setActiveView(view)} />
              )}

              {activeView === 'notifications' && (
                <NotificationCenter onNavigate={(view, reference) => {
                  setActiveView(view);
                  if (!reference) return;
                  if (/^\d{4}-\d{2}-\d{2}$/.test(reference)) {
                    setSelectedDate(reference);
                    return;
                  }
                  const linkedAppointment = appointments.find(appointment => appointment.id === reference);
                  if (linkedAppointment) setSelectedDate(jerusalemDateKey(new Date(linkedAppointment.start_time)));
                }} />
              )}

              {activeView === 'business' && (
                <section className="space-y-5">
                  <header>
                    <p className="mb-1 text-[10px] font-semibold tracking-[0.14em] text-[#a18476]">פרטי העסק</p>
                    <h2 className="text-[25px] font-semibold text-[#4c2031] sm:text-[28px]">העסק שלי</h2>
                  </header>
                  <section className="grid grid-cols-2 gap-2 rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-3 sm:hidden" aria-label="שלבי הקמה ניידים">
                    <button type="button" onClick={()=>setActiveView('services')} className="min-h-11 rounded-xl border border-[#eadbd2] text-xs font-bold">שירותים ומחירים</button>
                    <button type="button" onClick={()=>setActiveView('settings')} className="min-h-11 rounded-xl border border-[#eadbd2] text-xs font-bold">שעות פעילות</button>
                  </section>
                  <div className="flex flex-wrap gap-2">
                    <a href={`/${encodeURIComponent(business.slug)}`} target="_blank" rel="noreferrer" className="min-h-11 rounded-xl bg-[#5a2439] px-4 py-3 text-xs font-bold text-white">פתיחת קישור ההזמנות</a>
                    <button type="button" onClick={async()=>{try{await navigator.clipboard.writeText(`${window.location.origin}/${encodeURIComponent(business.slug)}`);setLinkMessage('קישור ההזמנות הועתק.');}catch{setLinkMessage('לא ניתן להעתיק את הקישור.');}}} className="min-h-11 rounded-xl border border-[#d9c8bd] px-4 py-2 text-xs font-bold">שיתוף קישור</button>
                    {linkMessage&&<p role="status" className="w-full text-xs">{linkMessage}</p>}
                  </div>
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
                  {forwardFeaturesAvailable ? <OnboardingWizard saveProgress={saveOnboardingProgress} onNavigate={(view) => setActiveView(view)} /> : <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5 text-xs leading-6 text-[#806d70]">הקמת התהליך המלא עדיין לא זמינה בגרסת Staging זו. הגדרות השעות והשירותים הקיימות נשארות פעילות.</div>}
                  <SettingsTab weeklyHours={business.weekly_hours} saveWeeklyHours={saveWeeklyHours} availabilityExceptions={availabilityExceptions} saveAvailabilityException={saveAvailabilityException} deleteAvailabilityException={deleteAvailabilityException} bookingPolicy={bookingPolicy} saveBookingPolicy={saveBookingPolicy} />
                  <CommunicationSettings profileId={business.id} />
                  {forwardFeaturesAvailable ? <AppearanceSettings businessType={business.business_type} businessName={business.business_name} saveAppearance={saveAppearance} /> : <div className="rounded-2xl border border-[#eadbd2] bg-[#fffdfa] p-5 text-xs leading-6 text-[#806d70]">גלריית העיצובים המלאה תופעל לאחר פריסת מיגרציית המוצר המאושרת. עמוד ההזמנות הקיים נשאר ללא שינוי.</div>}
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
