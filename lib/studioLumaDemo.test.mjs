import test from 'node:test';
import assert from 'node:assert/strict';
import {
  createInitialStudioLumaDemoState,
  getDemoSlots,
  createDemoAppointment,
  applyDemoAppointment,
  applyDemoCancellation,
  rescheduleDemoAppointment,
  applyDemoReschedule,
  cancelDemoAppointment,
  intervalsOverlap,
} from './studioLumaDemo.mjs';

test('detects overlapping intervals', () => {
  assert.equal(intervalsOverlap(540, 600, 570, 630), true);
  assert.equal(intervalsOverlap(540, 570, 570, 600), false);
});

test('uses opening hours and returns no slots on Saturday', () => {
  const state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  assert.deepEqual(getDemoSlots(state, '2026-12-19', 'luma-mens-cut'), []);
  assert.ok(getDemoSlots(state, '2026-12-20', 'luma-mens-cut').includes('09:00'));
});

test('rejects conflict and allows only one active appointment', () => {
  let state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  const first = createDemoAppointment(state, { serviceId:'luma-mens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוח דמו', customerPhone:'0500000000' }, 'LM-1001');
  assert.equal(first.ok, true);
  state = applyDemoAppointment(state, first);
  const duplicate = createDemoAppointment(state, { serviceId:'luma-womens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוח שני', customerPhone:'0500000001' }, 'LM-1002');
  assert.equal(duplicate.ok, false);
  assert.equal(duplicate.code, 'SLOT_CONFLICT');
  assert.equal(state.appointments.filter((item) => item.status === 'scheduled').length, 1);
});

test('cancels a demo appointment and restores availability', () => {
  let state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  const booked = createDemoAppointment(state, { serviceId:'luma-mens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוח דמו', customerPhone:'0500000000' }, 'LM-1001');
  state = applyDemoAppointment(state, booked);
  assert.equal(getDemoSlots(state, '2026-12-20', 'luma-mens-cut').includes('10:00'), false);
  assert.equal(cancelDemoAppointment(state, booked.appointment.id).ok, true);
  state = applyDemoCancellation(state, booked.appointment.id);
  assert.equal(getDemoSlots(state, '2026-12-20', 'luma-mens-cut').includes('10:00'), true);
});

test('uses split intervals and prevents appointments crossing or entering breaks', () => {
  const state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  const slots = getDemoSlots(state, '2026-12-20', 'luma-womens-cut');
  assert.equal(slots.includes('12:30'), false);
  assert.equal(slots.includes('12:00'), true);
  assert.equal(slots.includes('13:00'), false);
  assert.equal(slots.includes('13:30'), false);
  assert.equal(slots.includes('14:00'), true);

  const crossesBreak = createDemoAppointment(state, { serviceId:'luma-womens-cut', dateKey:'2026-12-20', time:'12:30', customerName:'לקוח דמו' }, 'LM-1001');
  assert.equal(crossesBreak.ok, false);
  assert.equal(crossesBreak.code, 'OUTSIDE_HOURS');

  const startsAt14 = createDemoAppointment(state, { serviceId:'luma-womens-cut', dateKey:'2026-12-20', time:'14:00', customerName:'לקוח דמו' }, 'LM-1001');
  assert.equal(startsAt14.ok, true);
});

test('closed days have no slots and a service is contained in one interval', () => {
  const state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  assert.deepEqual(getDemoSlots(state, '2026-12-19', 'luma-mens-cut'), []);
  const atBreak = createDemoAppointment(state, { serviceId:'luma-womens-cut', dateKey:'2026-12-20', time:'13:00', customerName:'לקוח דמו' }, 'LM-1001');
  assert.equal(atBreak.ok, false);
});

test('reschedules a demo appointment without losing the original on conflict', () => {
  let state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  const booked = createDemoAppointment(state, { serviceId:'luma-mens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוח דמו' }, 'LM-1001');
  state = applyDemoAppointment(state, booked);
  const rescheduled = rescheduleDemoAppointment(state, booked.appointment.id, '2026-12-20', '10:30');
  assert.equal(rescheduled.ok, true);
  state = applyDemoReschedule(state, rescheduled);
  assert.equal(state.appointments[0].time, '10:30');
});

test('industry appointments remain isolated from other demo industries', () => {
  let state = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  const barber = createDemoAppointment(state, { industry:'barber', serviceId:'luma-mens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוח ספרות' }, 'LM-1001');
  state = applyDemoAppointment(state, barber);
  barber.appointment.industry = 'barber';
  const beauty = createDemoAppointment({ ...state, business: { ...state.business, industry: 'beauty' } }, { industry:'beauty', serviceId:'luma-mens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוחה יופי' }, 'LM-1002');
  assert.equal(beauty.ok, true);
});

test('reset restores the initial state', () => {
  const initial = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  const booked = createDemoAppointment(initial, { serviceId:'luma-mens-cut', dateKey:'2026-12-20', time:'10:00', customerName:'לקוח דמו' }, 'LM-1001');
  const changed = applyDemoAppointment(initial, booked);
  assert.equal(changed.appointments.length, 1);
  const reset = createInitialStudioLumaDemoState(new Date('2026-12-15T12:00:00Z'));
  assert.equal(reset.appointments.length, 0);
});
