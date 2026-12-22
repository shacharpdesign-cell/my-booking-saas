const clientErrors = new Set([
  'INVALID_CUSTOMER',
  'INVALID_PHONE',
  'INVALID_LOCAL_DATE',
  'INVALID_START',
  'BUSINESS_NOT_FOUND',
  'SERVICE_NOT_FOUND',
  'SERVICE_INACTIVE',
  'OUTSIDE_HOURS',
  'OFF_GRID',
  'PAST_APPOINTMENT',
]);

export function bookingResultStatus(resultCode) {
  if (resultCode === 'BOOKED') return 201;
  if (resultCode === 'SLOT_CONFLICT') return 409;
  if (clientErrors.has(resultCode)) return 400;
  return 503;
}
