export function sanitizeOnboardingDraft(draft) {
  if (!draft || typeof draft !== 'object') return null;
  const businessType = draft.businessType === 'beauty' ? 'beauty' : draft.businessType === 'barber' ? 'barber' : '';
  if (!businessType) return null;
  const services = Array.isArray(draft.services) ? draft.services.slice(0, 20).map((service, index) => ({
    key: typeof service.key === 'string' && /^[a-z0-9][a-z0-9_-]{0,63}$/i.test(service.key)
      ? service.key.toLowerCase()
      : `service-${index + 1}`,
    name: typeof service.name === 'string' ? service.name.trim().slice(0, 120) : '',
    duration: Number(service.duration),
    price: Number(service.price),
  })).filter(service => service.name && Number.isInteger(service.duration) && service.duration > 0 && service.duration <= 480 && Number.isFinite(service.price) && service.price >= 0) : [];
  const workingDays = Array.isArray(draft.workingDays)
    ? [...new Set(draft.workingDays.map(Number).filter(day => Number.isInteger(day) && day >= 0 && day <= 6))].sort()
    : [];
  const timePattern = /^([01]\d|2[0-3]):[0-5]\d$/;
  const startTime = typeof draft.startTime === 'string' && timePattern.test(draft.startTime) ? draft.startTime : '09:00';
  const endTime = typeof draft.endTime === 'string' && timePattern.test(draft.endTime) ? draft.endTime : '18:00';
  const templateId = typeof draft.templateId === 'string' ? draft.templateId.slice(0, 30) : '';
  return {
    businessType: businessType === 'beauty' ? 'beauty' : 'barber',
    businessName: typeof draft.businessName === 'string' ? draft.businessName.trim().slice(0, 120) : '',
    phone: typeof draft.phone === 'string' ? draft.phone.replace(/[-\s]/g, '').slice(0, 30) : '',
    address: typeof draft.address === 'string' ? draft.address.trim().slice(0, 300) : '',
    slug: typeof draft.slug === 'string' ? draft.slug.trim().toLowerCase().replace(/[^a-z0-9-]/g, '').slice(0, 63) : '',
    services,
    workingDays,
    startTime,
    endTime,
    templateId,
  };
}
