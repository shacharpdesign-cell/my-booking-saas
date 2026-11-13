import { isBusinessType } from './businessModules.mjs';

export const BUSINESS_STATUSES = Object.freeze({
  ACTIVE: 'active',
  SUSPENDED: 'suspended',
});

export function validateBusinessInvitation(input) {
  const ownerEmail = typeof input?.ownerEmail === 'string' ? input.ownerEmail.trim().toLowerCase() : '';
  const businessName = typeof input?.businessName === 'string' ? input.businessName.trim() : '';
  const slug = typeof input?.slug === 'string' ? input.slug.trim().toLowerCase() : '';
  const businessType = input?.businessType;

  if (ownerEmail.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(ownerEmail)) return null;
  if (businessName.length < 2 || businessName.length > 120) return null;
  if (slug.length > 63 || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug)) return null;
  if (!isBusinessType(businessType)) return null;

  return { ownerEmail, businessName, slug, businessType };
}

export function isBusinessStatus(value) {
  return value === BUSINESS_STATUSES.ACTIVE || value === BUSINESS_STATUSES.SUSPENDED;
}