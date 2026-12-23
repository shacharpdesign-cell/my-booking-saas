export function validateSmartFillRules(input = {}) {
  const enabled = input.enabled === true;
  const responseTimeoutMinutes = Number(input.responseTimeoutMinutes ?? 30);
  const maxCustomers = Number(input.maxCustomers ?? 3);
  const offerExpirationMinutes = Number(input.offerExpirationMinutes ?? 60);
  if (!Number.isInteger(responseTimeoutMinutes) || responseTimeoutMinutes < 1 || responseTimeoutMinutes > 1440) return { valid:false, reason:'INVALID_TIMEOUT' };
  if (!Number.isInteger(maxCustomers) || maxCustomers < 1 || maxCustomers > 10) return { valid:false, reason:'INVALID_MAX_CUSTOMERS' };
  if (!Number.isInteger(offerExpirationMinutes) || offerExpirationMinutes < 5 || offerExpirationMinutes > 1440) return { valid:false, reason:'INVALID_EXPIRATION' };
  return { valid:true, enabled, defaults:{defaultTreatment:input.defaultTreatment || 'regular_booking', fallbackTreatment:input.fallbackTreatment || 'regular_booking', responseTimeoutMinutes, maxCustomers, offerExpirationMinutes} };
}

export function advanceOfferSequence({ offers = [], rankings = [], cursor = 0 } = {}) {
  const active = offers.filter((offer) => ['offered','accepted'].includes(offer.status));
  if (active.some((offer) => offer.status === 'accepted')) return { nextCustomerId:null, cancelledOfferIds:active.filter((offer) => offer.status === 'offered').map((offer) => offer.id), outcome:'filled' };
  const eligible = rankings.filter((ranking) => ranking.eligible !== false).slice(cursor);
  const next = eligible[0] || null;
  return { nextCustomerId:next?.customerId || null, cancelledOfferIds:next ? [] : active.map((offer) => offer.id), outcome:next ? 'continue' : 'exhausted' };
}

export function createGoogleCalendarUrl({ title,address,start,end,timeZone='Asia/Jerusalem' }) {
  const toUtcCompact = (value) => new Date(value).toISOString().replace(/[-:]/g,'').replace(/\.\d{3}/,'');
  const params = new URLSearchParams({ action:'TEMPLATE', text:title || 'תור', dates:`${toUtcCompact(start)}/${toUtcCompact(end)}`, ctz:timeZone, details:`כתובת: ${address || ''}` });
  return `https://calendar.google.com/calendar/render?${params.toString()}`;
}

export function createIcsEvent({ uid,title,address,start,end,timeZone='Asia/Jerusalem' }) {
  const compact = (value) => new Date(value).toISOString().replace(/[-:]/g,'').replace(/\.\d{3}Z$/,'Z');
  return ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//MyBooking//Appointments//HE','BEGIN:VEVENT',`UID:${uid || 'mybooking-event'}`,`DTSTAMP:${compact(new Date().toISOString())}`,`DTSTART:${compact(start)}`,`DTEND:${compact(end)}`,`SUMMARY:${String(title || 'תור').replace(/[,;\n]/g,' ')}`,`LOCATION:${String(address || '').replace(/[,;\n]/g,' ')}`,`X-WR-TIMEZONE:${timeZone}`,'END:VEVENT','END:VCALENDAR'].join('\r\n');
}

export function scheduleReviewRequest({ appointmentCompletedAt, delayMinutes=60, consent=true, duplicateKeys=[], idempotencyKey } = {}) {
  if (!appointmentCompletedAt) return { scheduled:false, reason:'NOT_COMPLETED' };
  if (consent !== true) return { scheduled:false, reason:'NO_CONSENT' };
  if (!idempotencyKey || duplicateKeys.includes(idempotencyKey)) return { scheduled:false, reason:'DUPLICATE' };
  const scheduledAt = new Date(new Date(appointmentCompletedAt).getTime() + Math.max(0, Number(delayMinutes)||0)*60000);
  return { scheduled:true, scheduledAt:scheduledAt.toISOString(), idempotencyKey, simulatedDelivery:true };
}

export function validateBrandImage({ url,type,sizeBytes } = {}) {
  if (!url) return { valid:true };
  if (!/^https:\/\//i.test(url)) return { valid:false, reason:'HTTPS_REQUIRED' };
  if (type && !['image/jpeg','image/png','image/webp'].includes(type)) return { valid:false, reason:'INVALID_TYPE' };
  if (Number(sizeBytes)>5*1024*1024) return { valid:false, reason:'MAX_SIZE' };
  return { valid:true };
}

export function evaluateClosure({ localDate, isFriday=false, isSaturday=false, jewishHoliday=false, enabled=false, shabbatEnabled=false, holidayEnabled=false, exceptionType=null } = {}) {
  if (!localDate) return { closed:false, reason:'VALID_DATE_REQUIRED' };
  if (exceptionType==='open_override') return { closed:false, reason:'MANUAL_OPEN' };
  if (exceptionType==='closed_override') return { closed:true, reason:'MANUAL_CLOSED' };
  if (!enabled) return { closed:false, reason:'FEATURE_DISABLED' };
  if (shabbatEnabled && (isFriday || isSaturday)) return { closed:true, reason:'SHABBAT' };
  if (holidayEnabled && jewishHoliday) return { closed:true, reason:'JEWISH_HOLIDAY' };
  return { closed:false, reason:'OPEN' };
}

export function prepareHealthDeclaration({ businessType, enabled=false, template='', version=1, acknowledgment=false, signature='' } = {}) {
  if (!['beauty','wellness'].includes(businessType)) return { required:false, liveCollection:false, reason:'INDUSTRY_NOT_SUPPORTED' };
  if (!enabled) return { required:false, liveCollection:false, reason:'FEATURE_DISABLED' };
  if (!template.trim()) return { required:true, liveCollection:false, reason:'TEMPLATE_REQUIRED' };
  return { required:true, liveCollection:false, reason:'AWAITING_PRIVACY_APPROVAL', acknowledgmentRequired:!acknowledgment, signatureRequired:!signature, templateVersion:version };
}
