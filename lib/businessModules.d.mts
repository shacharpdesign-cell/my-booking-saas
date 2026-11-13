export declare const BUSINESS_TYPES: Readonly<{
  BARBER: 'barber';
  TRAINER: 'trainer';
}>;

export type BusinessType = 'barber' | 'trainer';

export declare function isBusinessType(value: unknown): value is BusinessType;
export declare function getBusinessModule(value: unknown): BusinessType | null;