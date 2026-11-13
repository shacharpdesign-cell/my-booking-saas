import type { BusinessType } from './businessModules.mjs';

export declare const BUSINESS_STATUSES: Readonly<{
  ACTIVE: 'active';
  SUSPENDED: 'suspended';
}>;

export declare function validateBusinessInvitation(input: unknown): {
  ownerEmail: string;
  businessName: string;
  slug: string;
  businessType: BusinessType;
} | null;

export declare function isBusinessStatus(value: unknown): value is 'active' | 'suspended';