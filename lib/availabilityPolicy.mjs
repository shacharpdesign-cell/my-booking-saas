const timePattern = /^([01]\d|2[0-3]):[0-5]\d$/;

export function validateAvailabilityException(input) {
  if (!input || typeof input !== 'object') return 'INVALID_EXCEPTION';
  if (!['closed_day','blocked_hours','vacation','holiday','availability_exception','recurring_exception'].includes(input.kind)) return 'INVALID_KIND';
  if (!/^\d{4}-\d{2}-\d{2}$/.test(input.startsOn || '') || !/^\d{4}-\d{2}-\d{2}$/.test(input.endsOn || input.startsOn || '')) return 'INVALID_DATE';
  if (input.endsOn && input.startsOn && input.endsOn < input.startsOn) return 'INVALID_RANGE';
  if (input.kind === 'blocked_hours' || input.kind === 'availability_exception') {
    if (!timePattern.test(input.startTime || '') || !timePattern.test(input.endTime || '') || input.startTime >= input.endTime) return 'INVALID_TIME_RANGE';
  }
  if (input.kind === 'recurring_exception' && (!/^(0[1-7]|[1-7])$/.test(input.weekday || '') || input.weekday === '')) return 'INVALID_WEEKDAY';
  return null;
}

export function exceptionBlocksSlot(exception, dateKey, startMinutes, endMinutes) {
  if (!exception || !exception.kind) return false;
  if (dateKey < exception.startsOn || dateKey > (exception.endsOn || exception.startsOn)) return false;
  if (['closed_day','vacation','holiday'].includes(exception.kind)) return true;
  if (exception.kind === 'recurring_exception') {
    const date = new Date(`${dateKey}T12:00:00Z`);
    const isoWeekday = date.getUTCDay() === 0 ? 7 : date.getUTCDay();
    if (String(isoWeekday) !== String(exception.weekday)) return false;
  }
  if (!exception.startTime || !exception.endTime) return false;
  const [startHour, startMinute] = exception.startTime.split(':').map(Number);
  const [endHour, endMinute] = exception.endTime.split(':').map(Number);
  const start = startHour * 60 + startMinute;
  const end = endHour * 60 + endMinute;
  return startMinutes < end && endMinutes > start;
}

export function validateBookingPolicy(policy) {
  if (!policy) return 'INVALID_POLICY';
  if (!Number.isInteger(policy.leadTimeMinutes) || policy.leadTimeMinutes < 0 || policy.leadTimeMinutes > 10080) return 'INVALID_LEAD_TIME';
  if (!Number.isInteger(policy.advanceBookingDays) || policy.advanceBookingDays < 1 || policy.advanceBookingDays > 365) return 'INVALID_ADVANCE_WINDOW';
  if (!Number.isInteger(policy.bufferMinutes) || policy.bufferMinutes < 0 || policy.bufferMinutes > 240) return 'INVALID_BUFFER';
  if (!Number.isInteger(policy.rescheduleNoticeHours) || policy.rescheduleNoticeHours < 0 || policy.rescheduleNoticeHours > 720) return 'INVALID_RESCHEDULE_POLICY';
  return null;
}
