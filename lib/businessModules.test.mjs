import assert from 'node:assert/strict';
import test from 'node:test';
import { BUSINESS_TYPES, getBusinessModule, isBusinessType } from './businessModules.mjs';

test('accepts the supported business module types', () => {
  assert.equal(isBusinessType(BUSINESS_TYPES.BARBER), true);
  assert.equal(isBusinessType(BUSINESS_TYPES.BEAUTY), true);
  assert.equal(isBusinessType(BUSINESS_TYPES.TRAINER), true);
  assert.equal(isBusinessType(BUSINESS_TYPES.WELLNESS), true);
  assert.equal(getBusinessModule(BUSINESS_TYPES.BARBER), 'barber');
  assert.equal(getBusinessModule(BUSINESS_TYPES.BEAUTY), 'beauty');
  assert.equal(getBusinessModule(BUSINESS_TYPES.TRAINER), 'trainer');
  assert.equal(getBusinessModule(BUSINESS_TYPES.WELLNESS), 'wellness');
});

test('does not route unknown or missing business types', () => {
  for (const value of [undefined, null, '', 'gym', 'Barber']) {
    assert.equal(isBusinessType(value), false);
    assert.equal(getBusinessModule(value), null);
  }
});