export const DEMO_BUSINESSES_STORAGE_KEY = 'my-booking-demo-businesses-v1';

export const DEMO_BUSINESS_TYPES = Object.freeze({
  BARBER: 'barber',
  BEAUTY: 'beauty',
  TRAINER: 'trainer',
  WELLNESS: 'wellness',
});

export function validateDemoBusiness(input) {
  if (!input || typeof input !== 'object') return 'INVALID_BUSINESS';
  const name = typeof input.name === 'string' ? input.name.trim() : '';
  const slug = typeof input.slug === 'string' ? input.slug.trim().toLowerCase() : '';
  const contact = typeof input.contact === 'string' ? input.contact.trim() : '';
  if (name.length < 2 || name.length > 120) return 'INVALID_NAME';
  if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || slug.length > 63) return 'INVALID_SLUG';
  if (typeof contact !== 'string' || contact.length > 254) return 'INVALID_CONTACT';
  if (!Object.values(DEMO_BUSINESS_TYPES).includes(input.type)) return 'INVALID_TYPE';
  return null;
}

export function createDemoBusiness(input, now = new Date()) {
  const error = validateDemoBusiness(input);
  if (error) return { ok:false, code:error };
  const id = `demo-business-${now.getTime()}-${Math.random().toString(36).slice(2, 8)}`;
  const type = input.type;
  const suppliedServices = Array.isArray(input.services)
    ? input.services.filter((service) => service && typeof service.name === 'string' && service.name.trim()).map((service) => ({ id:service.id || `${id}-${Math.random().toString(36).slice(2,8)}`, name:service.name.trim(), duration:Number(service.duration), price:Number(service.price), category:service.category || 'טיפול' })).filter((service) => Number.isInteger(service.duration) && service.duration > 0 && Number.isFinite(service.price) && service.price >= 0)
    : null;
  const services = suppliedServices?.length
    ? suppliedServices
    : type === 'trainer'
    ? [
        { id:`${id}-session-1`, name:'Power Reformer', duration:50, price:180, category:'קבוצתי' },
        { id:`${id}-session-2`, name:'Strength 45', duration:45, price:140, category:'קבוצתי' },
        { id:`${id}-session-3`, name:'Run & Mobility', duration:60, price:160, category:'קבוצתי' },
      ]
    : type === 'wellness'
      ? [
          { id:`${id}-wellness-1`, name:'דיקור סיני', duration:60, price:280, category:'רפואה משלימה' },
          { id:`${id}-wellness-2`, name:'רפלקסולוגיה', duration:50, price:220, category:'רפלקסולוגיה' },
          { id:`${id}-wellness-3`, name:'שיאצו', duration:60, price:260, category:'שיאצו' },
          { id:`${id}-wellness-4`, name:'עיסוי טיפולית', duration:75, price:320, category:'עיסוי' },
          { id:`${id}-wellness-5`, name:'ייעוץ נטורופתיה', duration:45, price:300, category:'ייעוץ' },
        ]
    : type === 'beauty'
      ? [
          { id:`${id}-beauty-1`, name:'ניקוי עמוק לפנים', duration:60, price:360, category:'טיפול עור' },
          { id:`${id}-beauty-2`, name:'טיפול לחות וזוהר', duration:50, price:320, category:'הידרציה' },
          { id:`${id}-beauty-3`, name:'טיפול פנים אנטי-אייגינג', duration:75, price:480, category:'טיפול מתקדם' },
          { id:`${id}-beauty-4`, name:'ייעוץ עור אישי', duration:30, price:180, category:'ייעוץ' },
          { id:`${id}-beauty-5`, name:'עיצוב גבות', duration:30, price:140, category:'גבות' },
          { id:`${id}-beauty-6`, name:'הסרת שיער עדינה', duration:30, price:160, category:'הסרת שיער' },
        ]
      : [{ id:`${id}-service-1`, name:'תספורת ועיצוב', duration:45, price:180, category:'Hair Studio' }];
  return {
    ok:true,
    business:{
      id,
      name:input.name.trim(),
      slug:input.slug.trim().toLowerCase(),
      contact:input.contact.trim(),
      type,
      status:'active',
      template: type === 'beauty' ? 'beauty' : type === 'trainer' ? 'fit' : type === 'wellness' ? 'wellness' : 'barber',
      services,
      weeklyHours:{
        '0':{is_open:true,start:'09:00',end:'18:00',intervals:[{start:'09:00',end:'13:00'},{start:'14:00',end:'18:00'}]},
        '1':{is_open:true,start:'09:00',end:'18:00',intervals:[{start:'09:00',end:'18:00'}]},
        '2':{is_open:true,start:'09:00',end:'18:00',intervals:[{start:'09:00',end:'18:00'}]},
        '3':{is_open:true,start:'09:00',end:'18:00',intervals:[{start:'09:00',end:'18:00'}]},
        '4':{is_open:true,start:'09:00',end:'18:00',intervals:[{start:'09:00',end:'18:00'}]},
        '5':{is_open:true,start:'09:00',end:'14:00',intervals:[{start:'09:00',end:'14:00'}]},
        '6':{is_open:false,start:'09:00',end:'18:00',intervals:[]},
      },
      appointments:[],
      fitRegistrations:[],
      fitSessions:type === 'trainer' ? [
        { id:'fit-reformer', time:'07:30', capacity:8, occupied:5 },
        { id:'fit-strength', time:'12:00', capacity:6, occupied:6 },
        { id:'fit-mobility', time:'18:30', capacity:12, occupied:4 },
      ] : [],
      createdAt:now.toISOString(),
    },
  };
}

export function loadDemoBusinesses(defaultBusiness) {
  if (typeof window === 'undefined') return [defaultBusiness];
  try {
    const saved = window.sessionStorage.getItem(DEMO_BUSINESSES_STORAGE_KEY);
    if (!saved) return [defaultBusiness];
    const parsed = JSON.parse(saved);
    return Array.isArray(parsed) && parsed.length ? parsed : [defaultBusiness];
  } catch {
    return [defaultBusiness];
  }
}

export function saveDemoBusinesses(businesses) {
  if (typeof window === 'undefined') return;
  try { window.sessionStorage.setItem(DEMO_BUSINESSES_STORAGE_KEY, JSON.stringify(businesses)); } catch {}
}

export function validateFitCustomer(customerName, customerPhone) {
  const name = typeof customerName === 'string' ? customerName.trim() : '';
  const phone = typeof customerPhone === 'string' ? customerPhone.trim() : '';
  if (name.length < 2 || name.length > 80) return 'INVALID_CUSTOMER_NAME';
  if (!/^\+?[0-9\- ]{9,20}$/.test(phone)) return 'INVALID_CUSTOMER_PHONE';
  return null;
}

export function getFitSessionAvailability(session, registeredIds) {
  if (!session) return { available:0, full:true };
  const registeredCount = Array.isArray(registeredIds) && session.id ? registeredIds.filter((id) => id === session.id).length : 0;
  const available = Math.max(0, Number(session.capacity) - Number(session.occupied || 0) - registeredCount);
  return { available, full:available <= 0 };
}

export function registerFitSession(registrationsByBusiness, businessId, session, customerName, customerPhone) {
  const detailsError = validateFitCustomer(customerName, customerPhone);
  if (detailsError) return { ok:false, code:detailsError };
  const current = Array.isArray(registrationsByBusiness?.[businessId]) ? registrationsByBusiness[businessId] : [];
  if (current.includes(session?.id)) return { ok:false, code:'DUPLICATE_REGISTRATION' };
  const availability = getFitSessionAvailability(session, current);
  if (availability.full) return { ok:false, code:'CAPACITY_FULL' };
  return {
    ok:true,
    registrationsByBusiness:{ ...registrationsByBusiness, [businessId]:[...current, session.id] },
  };
}

export function cancelFitSession(registrationsByBusiness, businessId, sessionId) {
  const current = Array.isArray(registrationsByBusiness?.[businessId]) ? registrationsByBusiness[businessId] : [];
  if (!current.includes(sessionId)) return { ok:false, code:'REGISTRATION_NOT_FOUND' };
  return {
    ok:true,
    registrationsByBusiness:{ ...registrationsByBusiness, [businessId]:current.filter((id) => id !== sessionId) },
  };
}

export function rescheduleFitSession(registrationsByBusiness, businessId, fromSessionId, toSession) {
  if (!toSession?.id) return { ok:false, code:'NO_ALTERNATIVE' };
  const current = Array.isArray(registrationsByBusiness?.[businessId]) ? registrationsByBusiness[businessId] : [];
  if (!current.includes(fromSessionId)) return { ok:false, code:'REGISTRATION_NOT_FOUND' };
  if (current.includes(toSession.id)) return { ok:false, code:'DUPLICATE_REGISTRATION' };
  const availability = getFitSessionAvailability(toSession, current);
  if (availability.full) return { ok:false, code:'CAPACITY_FULL' };
  return {
    ok:true,
    registrationsByBusiness:{ ...registrationsByBusiness, [businessId]:current.filter((id) => id !== fromSessionId).concat(toSession.id) },
  };
}
