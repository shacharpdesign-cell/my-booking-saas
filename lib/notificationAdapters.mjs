export const NOTIFICATION_EVENTS = Object.freeze({
  CONFIRMATION: 'booking_confirmation',
  REMINDER: 'appointment_reminder',
  CANCELLATION: 'booking_cancellation',
  RESCHEDULE: 'booking_reschedule',
  TRAINER_CONFIRMATION: 'trainer_registration_confirmation',
  TRAINER_CANCELLATION: 'trainer_registration_cancellation',
  OWNER: 'owner_notification',
});

export function renderHebrewNotification(event, data = {}) {
  const business = data.businessName || 'העסק';
  const date = data.dateLabel || '';
  const time = data.timeLabel || '';
  switch (event) {
    case NOTIFICATION_EVENTS.CONFIRMATION:
      return `ההזמנה אושרה ב-${business}${date ? ` לתאריך ${date}` : ''}${time ? ` בשעה ${time}` : ''}.`;
    case NOTIFICATION_EVENTS.REMINDER:
      return `תזכורת: יש לכם תור ב-${business}${date ? ` בתאריך ${date}` : ''}${time ? ` בשעה ${time}` : ''}.`;
    case NOTIFICATION_EVENTS.CANCELLATION:
      return `ההזמנה ב-${business}${date ? ` לתאריך ${date}` : ''} בוטלה.`;
    case NOTIFICATION_EVENTS.RESCHEDULE:
      return `מועד ההזמנה ב-${business} עודכן${date ? ` לתאריך ${date}` : ''}${time ? ` בשעה ${time}` : ''}.`;
    case NOTIFICATION_EVENTS.TRAINER_CONFIRMATION:
      return `נרשמתם לאימון ב-${business}${date ? ` בתאריך ${date}` : ''}${time ? ` בשעה ${time}` : ''}.`;
    case NOTIFICATION_EVENTS.TRAINER_CANCELLATION:
      return `הרישום לאימון ב-${business} בוטל.`;
    case NOTIFICATION_EVENTS.OWNER:
      return `עדכון חדש עבור ${business}${date ? `: ${date}` : ''}${time ? ` בשעה ${time}` : ''}.`;
    default:
      throw new Error('Unknown notification event');
  }
}

export function createLocalTestNotification({ event, recipient, data, idempotencyKey }) {
  if (!event || !recipient || !idempotencyKey) throw new Error('Invalid notification payload');
  return {
    idempotencyKey,
    provider: 'local-test',
    status: 'queued',
    recipient,
    event,
    body: renderHebrewNotification(event, data),
  };
}

export async function sendLocalTestNotification(notification) {
  return { ...notification, status: 'delivered', deliveredAt: new Date().toISOString(), providerMessageId: `test-${notification.idempotencyKey}` };
}
