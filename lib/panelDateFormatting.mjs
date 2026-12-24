export const JERUSALEM_TIME_ZONE = 'Asia/Jerusalem';

export function dateKeyAtNoon(dateKey) {
  if (typeof dateKey !== 'string') return null;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dateKey)) return null;
  const date = new Date(`${dateKey}T12:00:00Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === dateKey ? date : null;
}

export function jerusalemDateKey(value) {
  let date;
  if (value instanceof Date) date = value;
  else if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) date = dateKeyAtNoon(value);
  else if (typeof value === 'string' || typeof value === 'number') date = new Date(value);
  else date = null;
  if (!date || !Number.isFinite(date.getTime())) return '';
  const parts = new Intl.DateTimeFormat('en-CA', {
    year: 'numeric', month: '2-digit', day: '2-digit', timeZone: JERUSALEM_TIME_ZONE,
  }).formatToParts(date);
  const fields = Object.fromEntries(parts.map(part => [part.type, part.value]));
  return `${fields.year}-${fields.month}-${fields.day}`;
}

export function shiftDateKey(dateKey, days) {
  const date = dateKeyAtNoon(dateKey);
  if (!date || !Number.isFinite(Number(days))) return '';
  date.setUTCDate(date.getUTCDate() + Number(days));
  return date.toISOString().slice(0, 10);
}

export function weekStarting(dateKey) {
  const date = dateKeyAtNoon(dateKey);
  if (!date) return '';
  return shiftDateKey(dateKey, -date.getUTCDay());
}

export function formatJerusalemDate(value, options = {}) {
  if (value === null || value === undefined || value === '') return '';
  let date;
  if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) {
    date = dateKeyAtNoon(value);
  } else {
    date = value instanceof Date ? value : new Date(value);
  }
  if (!date || !Number.isFinite(date.getTime())) return '';
  return new Intl.DateTimeFormat('he-IL', {
    ...options,
    timeZone: /^\d{4}-\d{2}-\d{2}$/.test(value) ? 'UTC' : JERUSALEM_TIME_ZONE,
  }).format(date);
}

export function formatJerusalemTime(value) {
  if (value === null || value === undefined || value === '') return '';
  const date = value instanceof Date ? value : new Date(value);
  if (!Number.isFinite(date.getTime())) return '';
  return new Intl.DateTimeFormat('he-IL', {
    hour: '2-digit', minute: '2-digit', hour12: false, timeZone: JERUSALEM_TIME_ZONE,
  }).format(date);
}
