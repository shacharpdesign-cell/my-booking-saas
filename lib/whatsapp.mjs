export function normalizeIsraeliPhone(value) {
  const compact = String(value || '').replace(/[^0-9+]/g, '');
  if (/^05[0-9]{8}$/.test(compact)) return `+972${compact.slice(1)}`;
  if (/^9725[0-9]{8}$/.test(compact)) return `+${compact}`;
  if (/^\+9725[0-9]{8}$/.test(compact)) return compact;
  return null;
}

export function buildWhatsAppUrl(phone, message) {
  const normalized = normalizeIsraeliPhone(phone);
  if (!normalized) return null;
  const digits = normalized.replace(/^\+/, '');
  return `https://wa.me/${digits}?text=${encodeURIComponent(String(message || '').trim())}`;
}

export function buildBookingWhatsAppMessage({ businessName, customerName, serviceName, dateLabel, timeLabel, bookingUrl }) {
  const parts = [`שלום ${String(customerName || '').trim()}`];
  if (businessName) parts.push(`ההודעה מ${businessName}`);
  if (serviceName) parts.push(`לגבי ${serviceName}`);
  if (dateLabel || timeLabel) parts.push(`${dateLabel || ''}${dateLabel && timeLabel ? ' בשעה ' : ''}${timeLabel || ''}`.trim());
  if (bookingUrl) parts.push(`לצפייה באפשרות ולחיזוק ההזמנה: ${bookingUrl}`);
  parts.push('מענה זה מבקש אישור בלבד ונשלח ידנית על ידי העסק.');
  return parts.join(' | ');
}
