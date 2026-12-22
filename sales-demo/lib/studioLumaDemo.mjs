export const DEMO_STORAGE_KEY = 'my-booking-studio-luma-demo-v1';

export function createInitialStudioLumaDemoState(now = new Date()) {
  const date = new Date(now);
  while (date.getUTCDay() === 6) date.setUTCDate(date.getUTCDate() + 1);
  if (date.getUTCDay() === 5) date.setUTCDate(date.getUTCDate() + 2);
  const defaultDate = date.toISOString().slice(0, 10);
  return {
    version: 1,
    business: {
      name: 'Studio Luma',
      type: 'barber',
      slug: 'studio-luma-demo',
      city: 'תל אביב',
      cancellationNoticeHours: 24,
      intervalMinutes: 30,
      weeklyHours: {
        '0': { is_open: true, start: '09:00', end: '18:00', intervals: [{ start: '09:00', end: '13:00' }, { start: '14:00', end: '18:00' }] },
        '1': { is_open: true, start: '09:00', end: '18:00' },
        '2': { is_open: true, start: '09:00', end: '18:00' },
        '3': { is_open: true, start: '09:00', end: '18:00' },
        '4': { is_open: true, start: '09:00', end: '18:00' },
        '5': { is_open: true, start: '09:00', end: '14:00' },
        '6': { is_open: false, start: '09:00', end: '18:00' },
      },
    },
    services: [
      { id: 'luma-womens-cut', name: 'תספורת נשים', duration: 60, price: 180 },
      { id: 'luma-mens-cut', name: 'תספורת גברים', duration: 30, price: 90 },
      { id: 'luma-blowdry', name: 'פן ועיצוב שיער', duration: 45, price: 120 },
      { id: 'luma-roots', name: 'צבע שורשים', duration: 90, price: 260 },
      { id: 'luma-full-color', name: 'צבע מלא', duration: 120, price: 420 },
      { id: 'luma-repair', name: 'טיפול ושיקום שיער', duration: 60, price: 220 },
    ],
    appointments: [],
    nextReference: 1001,
    defaultDate,
  };
}

function timeToMinutes(time) {
  const match = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(time);
  return match ? Number(match[1]) * 60 + Number(match[2]) : -1;
}

function minutesToTime(minutes) {
  return `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`;
}

export function getOpeningWindows(state, dateKey) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dateKey)) return [];
  const date = new Date(`${dateKey}T12:00:00Z`);
  if (Number.isNaN(date.getTime())) return [];
  const day = state.business.weeklyHours[String(date.getUTCDay())];
  if (!day?.is_open) return [];
  const intervals = Array.isArray(day.intervals) && day.intervals.length
    ? day.intervals
    : typeof day.start === 'string' && typeof day.end === 'string'
      ? [{ start: day.start, end: day.end }]
      : [];
  let previousEnd = -1;
  const normalized = [];
  for (const interval of intervals) {
    if (!interval || typeof interval.start !== 'string' || typeof interval.end !== 'string') return [];
    const start = timeToMinutes(interval.start);
    const end = timeToMinutes(interval.end);
    if (start < 0 || end <= start || start < previousEnd) return [];
    previousEnd = end;
    normalized.push({ start, end });
  }
  return normalized;
}

export function getOpeningWindow(state, dateKey) {
  const windows = getOpeningWindows(state, dateKey);
  return windows.length === 1 ? windows[0] : null;
}

export function intervalsOverlap(startA, endA, startB, endB) {
  return startA < endB && startB < endA;
}

export function getDemoSlots(state, dateKey, serviceId) {
  const service = state.services.find((item) => item.id === serviceId);
  const windows = getOpeningWindows(state, dateKey);
  if (!service || !windows.length) return [];
  const slots = [];
  for (const window of windows) {
  for (let start = window.start; start + service.duration <= window.end; start += state.business.intervalMinutes) {
    const end = start + service.duration;
    const conflict = state.appointments.some((appointment) => {
      if (appointment.status !== 'scheduled' || appointment.date !== dateKey) return false;
      const appointmentIndustry = appointment.industry || 'barber';
      const currentIndustry = state.business.industry || 'barber';
      if (appointmentIndustry !== currentIndustry) return false;
      return intervalsOverlap(start, end, appointment.startMinutes, appointment.endMinutes);
    });
    if (!conflict) slots.push(minutesToTime(start));
  }
  }
  return [...new Set(slots)].sort();
}

export function createDemoAppointment(state, input, referenceNumber) {
  const service = state.services.find((item) => item.id === input.serviceId);
  if (!service) return { ok: false, code: 'INVALID_SERVICE' };
  if (!input.customerName?.trim() || input.customerName.trim().length > 80) return { ok: false, code: 'INVALID_CUSTOMER' };
  const windows = getOpeningWindows(state, input.dateKey);
  const start = timeToMinutes(input.time);
  const fitsInterval = windows.some((window) => start >= window.start && start + service.duration <= window.end);
  if (!fitsInterval) return { ok: false, code: 'OUTSIDE_HOURS' };
  const end = start + service.duration;
  const conflict = state.appointments.some((appointment) =>
    appointment.status === 'scheduled'
    && appointment.date === input.dateKey
    && (appointment.industry || 'barber') === (input.industry || 'barber')
    && intervalsOverlap(start, end, appointment.startMinutes, appointment.endMinutes));
  if (conflict) return { ok: false, code: 'SLOT_CONFLICT' };

  const reference = referenceNumber ?? `LM-${state.nextReference}`;
  const appointment = {
    id: `demo-${state.nextReference}`,
    reference,
    serviceId: service.id,
    serviceName: service.name,
    duration: service.duration,
    price: service.price,
    date: input.dateKey,
    time: input.time,
    startMinutes: start,
    endMinutes: end,
    customerName: input.customerName.trim(),
    customerPhone: input.customerPhone?.trim() || 'דמו בלבד',
    status: 'scheduled',
    industry: input.industry || 'barber',
  };
  return { ok: true, appointment };
}

export function cancelDemoAppointment(state, appointmentId) {
  const appointment = state.appointments.find((item) => item.id === appointmentId);
  if (!appointment || appointment.status !== 'scheduled') return { ok: false, code: 'CANCELLATION_UNAVAILABLE' };
  return { ok: true, appointmentId };
}

export function applyDemoAppointment(state, result) {
  if (!result.ok) return state;
  const nextReference = state.nextReference + 1;
  return {
    ...state,
    appointments: [...state.appointments, result.appointment],
    nextReference,
  };
}

export function rescheduleDemoAppointment(state, appointmentId, dateKey, time) {
  const appointment = state.appointments.find((item) => item.id === appointmentId);
  if (!appointment || appointment.status !== 'scheduled') return { ok:false, code:'RESCHEDULE_UNAVAILABLE' };
  const service = state.services.find((item) => item.id === appointment.serviceId);
  const windows = getOpeningWindows(state, dateKey);
  const start = timeToMinutes(time);
  if (!service || !windows.some((window) => start >= window.start && start + service.duration <= window.end)) return { ok:false, code:'OUTSIDE_HOURS' };
  const end = start + service.duration;
  const conflict = state.appointments.some((item) => item.id !== appointmentId && item.status === 'scheduled' && item.date === dateKey && intervalsOverlap(start, end, item.startMinutes, item.endMinutes));
  if (conflict) return { ok:false, code:'SLOT_CONFLICT' };
  return { ok:true, appointmentId, dateKey, time, startMinutes:start, endMinutes:end };
}

export function applyDemoReschedule(state, result) {
  if (!result.ok) return state;
  return { ...state, appointments:state.appointments.map((appointment) => appointment.id === result.appointmentId ? { ...appointment, date:result.dateKey, time:result.time, startMinutes:result.startMinutes, endMinutes:result.endMinutes } : appointment) };
}

export function applyDemoCancellation(state, appointmentId) {
  return {
    ...state,
    appointments: state.appointments.map((appointment) =>
      appointment.id === appointmentId && appointment.status === 'scheduled'
        ? { ...appointment, status: 'cancelled', cancelledAt: new Date().toISOString() }
        : appointment),
  };
}
