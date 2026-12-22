const timePattern = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;

export function getDayIntervals(day) {
  if (!day || day.is_open !== true) return [];
  if (Object.hasOwn(day, 'intervals')) {
    return Array.isArray(day.intervals) ? day.intervals : null;
  }
  if (typeof day.start === 'string' && typeof day.end === 'string') {
    return [{ start: day.start, end: day.end }];
  }
  return null;
}

export function isValidWeeklyHours(value) {
  if (value === null || value === undefined) return true;
  if (typeof value !== 'object' || Array.isArray(value)) return false;

  for (const [dayKey, day] of Object.entries(value)) {
    if (!/^[0-6]$/.test(dayKey)) return false;
    if (day === null) continue;
    if (typeof day !== 'object' || Array.isArray(day) || typeof day.is_open !== 'boolean') return false;

    const hasStart = Object.hasOwn(day, 'start');
    const hasEnd = Object.hasOwn(day, 'end');
    if (hasStart && (typeof day.start !== 'string' || !timePattern.test(day.start))) return false;
    if (hasEnd && (typeof day.end !== 'string' || !timePattern.test(day.end))) return false;

    if (day.is_open) {
      const intervals = getDayIntervals(day);
      if (!intervals || intervals.length === 0) return false;
      for (let index = 0; index < intervals.length; index += 1) {
        const interval = intervals[index];
        if (!interval || typeof interval !== 'object' || Array.isArray(interval)
          || typeof interval.start !== 'string' || typeof interval.end !== 'string'
          || !timePattern.test(interval.start) || !timePattern.test(interval.end)
          || interval.start >= interval.end) return false;
        if (index > 0 && interval.start < intervals[index - 1].end) return false;
      }
      for (let index = 1; index < intervals.length; index += 1) {
        if (intervals[index].start < intervals[index - 1].start) return false;
      }
    }
  }
  return true;
}

export function createWeeklyHoursDraft(value) {
  if (!isValidWeeklyHours(value)) return null;

  return Object.fromEntries(Array.from({ length: 7 }, (_, index) => {
    const day = value?.[index];
    const intervals = getDayIntervals(day);
    return [String(index), {
      ...(day && typeof day === 'object' ? day : {}),
      is_open: day?.is_open === true,
      start: typeof day?.start === 'string' ? day.start : '09:00',
      end: typeof day?.end === 'string' ? day.end : '17:00',
      intervals: intervals?.map((interval) => ({ start: interval.start, end: interval.end }))
        || [{ start: '09:00', end: '17:00' }],
    }];
  }));
}
