export const NOTIFICATION_EVENT_TYPES = Object.freeze({
  BOOKING_CREATED:'booking_created', BOOKING_CONFIRMED:'booking_confirmed',
  ATTENDANCE_REQUESTED:'attendance_confirmation_requested', ATTENDANCE_CONFIRMED:'attendance_confirmed',
  APPOINTMENT_REMINDER:'appointment_reminder_due', APPOINTMENT_RESCHEDULED:'appointment_rescheduled',
  APPOINTMENT_CANCELLED:'appointment_cancelled', FIT_REGISTERED:'group_fitness_registration_created',
  FIT_CANCELLED:'group_fitness_registration_cancelled', FIT_CAPACITY:'group_fitness_capacity_available',
  SMART_GROWTH:'smart_growth_opportunity_created', OWNER_ALERT:'owner_notification',
});

export const NOTIFICATION_JOB_STATES = Object.freeze(['pending','scheduled','processing','simulated','sent','delivered','failed','cancelled','skipped']);

export function normalizeReminderHours(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) && number >= 0 && number <= 720 ? number : fallback;
}

export function scheduleAppointmentReminders({ appointmentStart, settings = {}, now = new Date(), clock = 'Asia/Jerusalem' }) {
  const start = new Date(appointmentStart);
  if (!Number.isFinite(start.getTime())) throw new Error('Invalid appointment start');
  const base = new Date(now);
  if (!Number.isFinite(base.getTime())) throw new Error('Invalid clock');
  const hours24 = normalizeReminderHours(settings.attendanceReminderHours, 24);
  const additional = settings.additionalReminderHours == null
    ? null
    : normalizeReminderHours(settings.additionalReminderHours, 2);
  const first = new Date(start.getTime() - hours24 * 60 * 60 * 1000);
  const second = additional == null ? null : new Date(start.getTime() - additional * 60 * 60 * 1000);
  const jobs = [];
  if (settings.confirmationEnabled !== false) {
    jobs.push({ kind:'booking_confirmation', scheduledAt:base.toISOString(), status:'scheduled' });
  }
  if (settings.attendanceConfirmationEnabled !== false) {
    jobs.push({ kind:'attendance_confirmation', scheduledAt:first <= base ? base.toISOString() : first.toISOString(), status:'scheduled' });
  }
  if (settings.reminderEnabled !== false && second) {
    jobs.push({ kind:'appointment_reminder', scheduledAt:second <= base ? base.toISOString() : second.toISOString(), status:'scheduled' });
  }
  return jobs.map(job => ({ ...job, timezone:clock }));
}

export function cancellationInvalidatesJobs(jobIdentity, jobs) {
  return jobs.map(job => job.eventIdentity === jobIdentity && !['sent','delivered','simulated'].includes(job.status)
    ? { ...job, status:'cancelled' }
    : job);
}

export function rescheduleInvalidatesJobs(jobIdentity, jobs) {
  return jobs.map(job => job.eventIdentity === jobIdentity && ['pending','scheduled','failed','processing'].includes(job.status)
    ? { ...job, status:'cancelled', lastError:'Invalidated after appointment reschedule' }
    : job);
}

export function createDeduplicationIdentity({ profileId, eventType, eventIdentity, recipientKind, recipientReference = '', channel = 'internal', scheduledAt = '' }) {
  const parts = [profileId, eventType, eventIdentity, recipientKind, recipientReference, channel, scheduledAt];
  return parts.join(':').replace(/\s+/g,' ').slice(0, 500);
}

export class SimulatedWhatsAppProvider {
  constructor({ failOnAttempt = null } = {}) { this.failOnAttempt = failOnAttempt; }
  async dispatch(job, attempt = 1) {
    if (this.failOnAttempt === attempt) return { ok:false, state:'failed', error:'SIMULATED_PROVIDER_FAILURE', retryable:true };
    return { ok:true, state:'simulated', providerMessageId:`simulated-${job.deduplicationKey}`, deliveredAt:new Date().toISOString() };
  }
}

export function applyJobRetry(job, now = new Date(), maxAttempts = 5) {
  const attemptCount = (job.attemptCount || 0) + 1;
  if (attemptCount >= maxAttempts) return { ...job, status:'failed', attemptCount, nextAttemptAt:null, lastError:'MAX_RETRIES_REACHED' };
  const delaySeconds = Math.min(900, 30 * (2 ** Math.max(0, attemptCount - 1)));
  return { ...job, status:'failed', attemptCount, nextAttemptAt:new Date(now.getTime() + delaySeconds * 1000).toISOString(), lastError:'PROVIDER_RETRY' };
}

export function claimDueJobs(jobs, { now = new Date(), workerId = 'local-worker', limit = 10 } = {}) {
  const nowTime = now.getTime();
  const claimed = [];
  const remaining = jobs.map(job => {
    if (claimed.length >= limit) return job;
    const due = job.status === 'scheduled' || job.status === 'pending' || (job.status === 'failed' && job.nextAttemptAt);
    const scheduledTime = new Date(job.scheduledAt).getTime();
    const retryTime = job.nextAttemptAt ? new Date(job.nextAttemptAt).getTime() : -Infinity;
    if (due && Math.min(scheduledTime, retryTime === -Infinity ? scheduledTime : retryTime) <= nowTime) {
      claimed.push({ ...job, status:'processing', claimedAt:now.toISOString(), claimedBy:workerId });
      return claimed.at(-1);
    }
    return job;
  });
  return { claimed, remaining };
}

export function recoverStaleJobs(jobs, { now = new Date(), staleAfterMinutes = 30 } = {}) {
  const cutoff = now.getTime() - staleAfterMinutes * 60 * 1000;
  return jobs.map(job => job.status === 'processing' && job.claimedAt && new Date(job.claimedAt).getTime() < cutoff
    ? { ...job, status:'pending', claimedAt:null, claimedBy:null, lastError:'STALE_CLAIM_RECOVERED' }
    : job);
}
