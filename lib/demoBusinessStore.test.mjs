import assert from 'node:assert/strict';
import test from 'node:test';
import { cancelFitSession, createDemoBusiness, registerFitSession, rescheduleFitSession, validateDemoBusiness, validateFitCustomer } from './demoBusinessStore.mjs';

test('creates independent salon, beauty, wellness and trainer demo businesses', () => {
  for (const type of ['barber','beauty','wellness','trainer']) {
    const result = createDemoBusiness({ name:`עסק ${type}`, slug:`demo-${type}`, contact:'owner@example.test', type }, new Date('2026-12-16T12:00:00Z'));
    assert.equal(result.ok, true);
    assert.equal(result.business.type, type);
    assert.ok(result.business.services.length > 0);
  }
});

test('preserves custom Beauty treatments independently', () => {
  const first = createDemoBusiness({ name:'Pearl Clinic', slug:'pearl-clinic', contact:'one@test.test', type:'beauty', services:[{id:'first',name:'Signature Facial',duration:80,price:590,category:'Facial'}] });
  const second = createDemoBusiness({ name:'Luma Clinic', slug:'luma-clinic', contact:'two@test.test', type:'beauty', services:[{id:'second',name:'Pigment Consultation',duration:45,price:240,category:'Consultation'}] });
  assert.equal(first.business.services[0].name, 'Signature Facial');
  assert.equal(first.business.services[0].duration, 80);
  assert.equal(first.business.services[0].price, 590);
  assert.equal(second.business.services[0].name, 'Pigment Consultation');
  assert.equal(second.business.services[0].price, 240);
  assert.notEqual(first.business.id, second.business.id);
});

test('creates independent trainer catalogs and capacity configurations', () => {
  const first = createDemoBusiness({ name:'Forma North', slug:'forma-north', contact:'one@forma.test', type:'trainer' }, new Date('2026-12-16T12:00:00Z'));
  const second = createDemoBusiness({ name:'Pulse South', slug:'pulse-south', contact:'two@pulse.test', type:'trainer' }, new Date('2026-12-16T12:00:01Z'));
  assert.deepEqual(first.business.services.map((service) => service.name), ['Power Reformer','Strength 45','Run & Mobility']);
  assert.equal(first.business.fitSessions.length, 3);
  assert.equal(first.business.fitSessions[1].occupied, 6);
  assert.equal(first.business.fitSessions[1].capacity, 6);
  assert.notEqual(first.business.id, second.business.id);
  assert.notEqual(first.business.services[0].id, second.business.services[0].id);
});

test('creates independent Wellness treatment catalogs', () => {
  const first=createDemoBusiness({name:'Sage North',slug:'sage-north',contact:'one@sage.test',type:'wellness'});
  const second=createDemoBusiness({name:'Root South',slug:'root-south',contact:'two@root.test',type:'wellness'});
  assert.equal(first.ok,true);
  assert.equal(first.business.template,'wellness');
  assert.deepEqual(first.business.services.map(service=>service.name),['דיקור סיני','רפלקסולוגיה','שיאצו','עיסוי טיפולית','ייעוץ נטורופתיה']);
  assert.notEqual(first.business.id,second.business.id);
});

test('validates and persists isolated FIT registrations deterministically', () => {
  assert.equal(validateFitCustomer('', '0500000000'), 'INVALID_CUSTOMER_NAME');
  assert.equal(validateFitCustomer('מתאמנת דמו', 'invalid'), 'INVALID_CUSTOMER_PHONE');

  const personal={id:'fit-personal',time:'07:30',capacity:1,occupied:0};
  const strength={id:'fit-strength',time:'12:00',capacity:6,occupied:6};
  const first=registerFitSession({},'forma-one',personal,'מתאמנת דמו','0500000000');
  assert.equal(first.ok,true);
  assert.deepEqual(first.registrationsByBusiness['forma-one'],['fit-personal']);
  assert.equal(registerFitSession(first.registrationsByBusiness,'forma-one',personal,'מתאמנת דמו','0500000000').code,'DUPLICATE_REGISTRATION');
  assert.equal(registerFitSession({},'forma-two',strength,'מתאמן דמו','0500000001').code,'CAPACITY_FULL');

  const cancelled=cancelFitSession(first.registrationsByBusiness,'forma-one','fit-personal');
  assert.deepEqual(cancelled.registrationsByBusiness['forma-one'],[]);

  const mobility={id:'fit-mobility',time:'18:30',capacity:12,occupied:4};
  const rescheduled=rescheduleFitSession(first.registrationsByBusiness,'forma-one','fit-personal',mobility);
  assert.equal(rescheduled.ok,true);
  assert.deepEqual(rescheduled.registrationsByBusiness['forma-one'],['fit-mobility']);
});

test('rejects invalid demo business names, slugs and types', () => {
  assert.equal(validateDemoBusiness({name:'',slug:'bad',contact:'',type:'barber'}), 'INVALID_NAME');
  assert.equal(validateDemoBusiness({name:'Hair Studio',slug:'bad slug',contact:'owner@example.test',type:'barber'}), 'INVALID_SLUG');
  assert.equal(validateDemoBusiness({name:'Hair Studio',slug:'hair-studio',contact:'owner@example.test',type:'unknown'}), 'INVALID_TYPE');
});
