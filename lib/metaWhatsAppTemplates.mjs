export const META_TEMPLATE_EVENTS = Object.freeze([
  'appointment_booking_confirmation',
  'appointment_reminder_24h',
  'appointment_reminder_closer',
  'attendance_confirmation_request',
  'appointment_rescheduled',
  'appointment_cancelled',
  'group_registration_confirmation',
  'group_reminder',
  'group_schedule_change',
  'smart_growth_available_offer',
]);

export const META_TEMPLATE_DRAFTS = Object.freeze([
  { eventType:'appointment_booking_confirmation', name:'mybooking_appointment_confirmed', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'שלום {{1}}, ההזמנה ב-{{2}} אושרה לתאריך {{3}} בשעה {{4}}.' },
  { eventType:'appointment_reminder_24h', name:'mybooking_appointment_reminder_24h', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'תזכורת: {{1}}, יש לכם תור ב-{{2}} מחר בשעה {{3}}.' },
  { eventType:'appointment_reminder_closer', name:'mybooking_appointment_reminder_soon', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'תזכורת: התור ב-{{1}} מתקרב. מועד: {{2}} בשעה {{3}}.' },
  { eventType:'attendance_confirmation_request', name:'mybooking_attendance_confirm', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'האם תאשרו את ההגעה ל-{{1}} בתאריך {{2}}? {{3}}' },
  { eventType:'appointment_rescheduled', name:'mybooking_appointment_rescheduled', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'מועד ההזמנה ב-{{1}} עודכן ל-{{2}} בשעה {{3}}.' },
  { eventType:'appointment_cancelled', name:'mybooking_appointment_cancelled', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'ההזמנה ב-{{1}} לתאריך {{2}} בוטלה. {{3}}' },
  { eventType:'group_registration_confirmation', name:'mybooking_group_registered', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'נרשמתם לשיעור {{1}} ב-{{2}} בתאריך {{3}} בשעה {{4}}.' },
  { eventType:'group_reminder', name:'mybooking_group_reminder', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'תזכורת לשיעור {{1}}: {{2}} בשעה {{3}}.' },
  { eventType:'group_schedule_change', name:'mybooking_group_schedule_changed', category:'UTILITY', languageCode:'he', status:'draft', contentPreview:'לוח השיעור {{1}} עודכן. המועד החדש: {{2}} בשעה {{3}}.' },
  { eventType:'smart_growth_available_offer', name:'mybooking_available_offer', category:'MARKETING', languageCode:'he', status:'draft', contentPreview:'נפתח מקום מתאים ב-{{1}}. לצפייה באפשרות: {{2}}' },
]);

export function getTemplateDraft(eventType) {
  return META_TEMPLATE_DRAFTS.find(template => template.eventType===eventType) || null;
}
