export const BUSINESS_TYPES = Object.freeze({
  BARBER: 'barber',
  BEAUTY: 'beauty',
  TRAINER: 'trainer',
  WELLNESS: 'wellness',
});

export function isBusinessType(value) {
  return value === BUSINESS_TYPES.BARBER || value === BUSINESS_TYPES.BEAUTY || value === BUSINESS_TYPES.TRAINER || value === BUSINESS_TYPES.WELLNESS;
}

export function getBusinessModule(value) {
  return isBusinessType(value) ? value : null;
}