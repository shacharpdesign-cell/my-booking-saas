export const BUSINESS_TYPES = Object.freeze({
  BARBER: 'barber',
  TRAINER: 'trainer',
});

export function isBusinessType(value) {
  return value === BUSINESS_TYPES.BARBER || value === BUSINESS_TYPES.TRAINER;
}

export function getBusinessModule(value) {
  return isBusinessType(value) ? value : null;
}