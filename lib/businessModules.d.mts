export declare const BUSINESS_TYPES: Readonly<{
  BARBER: 'barber';
  BEAUTY: 'beauty';
  TRAINER: 'trainer';
  WELLNESS: 'wellness';
}>;

export type BusinessType = 'barber' | 'beauty' | 'trainer' | 'wellness';

export declare function isBusinessType(value: unknown): value is BusinessType;
export declare function getBusinessModule(value: unknown): BusinessType | null;