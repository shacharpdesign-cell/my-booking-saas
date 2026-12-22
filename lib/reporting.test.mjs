import assert from 'node:assert/strict';
import test from 'node:test';
import { createHebrewCsv, summarizeAppointments } from './reporting.mjs';

test('distinguishes recorded revenue from expected booking value', () => {
  const summary = summarizeAppointments([
    {status:'completed',expectedValue:180,paymentStatus:'captured',paidValue:180},
    {status:'scheduled',expectedValue:220,paymentStatus:'none',paidValue:0},
    {status:'cancelled',expectedValue:100,paymentStatus:'none',paidValue:0},
  ]);
  assert.equal(summary.completed, 1);
  assert.equal(summary.cancelled, 1);
  assert.equal(summary.expectedValue, 500);
  assert.equal(summary.recordedRevenue, 180);
});

test('creates Hebrew Excel-compatible CSV with BOM', () => {
  const csv = createHebrewCsv([{name:'לקוח, בדיקה',value:10}], [{key:'name',label:'לקוח'},{key:'value',label:'ערך'}]);
  assert.ok(csv.startsWith('\uFEFF'));
  assert.match(csv, /"לקוח, בדיקה"/);
});
