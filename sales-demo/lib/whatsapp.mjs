export const WHATSAPP_PHONE = '972545810415';
export const WHATSAPP_DISPLAY_PHONE = '0545810415';

export function buildWhatsAppUrl(message) {
  const safeMessage = typeof message === 'string' ? message.trim().slice(0, 1000) : '';
  return `https://wa.me/${WHATSAPP_PHONE}${safeMessage ? `?text=${encodeURIComponent(safeMessage)}` : ''}`;
}

export function buildSalesInquiryMessage({ businessName = '', industry = '' } = {}) {
  const safeBusinessName = businessName.trim().slice(0, 120);
  const industryLabels = {
    barber: 'מספרה / ספרות',
    beauty: 'יופי / קוסמטיקה',
    fit: 'סטודיו פיטנס קבוצתי',
    wellness: 'רפואה משלימה / הוליסטיקה',
  };
  const industryLabel = industryLabels[industry] || '';
  const details = [
    safeBusinessName ? `שם העסק: ${safeBusinessName}` : '',
    industryLabel ? `תחום: ${industryLabel}` : '',
  ].filter(Boolean).join('\n');

  return [
    'שלום, ראיתי את הדמו של MyBooking.',
    'אשמח לשמוע על אפשרויות ההצטרפות וההקמה עבור העסק שלי.',
    details,
  ].filter(Boolean).join('\n\n');
}
