import test from 'node:test';
import assert from 'node:assert/strict';
import { getBrandTemplates, getBrandTemplate } from './brandTemplates.mjs';

 test('BARBER exposes exactly the TERRA NOIR LAVENDER templates', () => {
  assert.deepEqual(getBrandTemplates('barber').map(template => template.name), ['TERRA','NOIR','LAVENDER']);
});

test('BEAUTY exposes exactly the LUXURY SOFT NATURAL templates', () => {
  assert.deepEqual(getBrandTemplates('beauty').map(template => template.name), ['LUXURY','SOFT','NATURAL']);
});

test('template selection has distinct layouts and accents', () => {
  const templates = [...getBrandTemplates('barber'), ...getBrandTemplates('beauty')];
  assert.equal(new Set(templates.map(template => template.layout)).size, 6);
  assert.equal(new Set(templates.map(template => template.colors.accent)).size, 6);
  assert.equal(getBrandTemplate('beauty','soft').name, 'SOFT');
});
