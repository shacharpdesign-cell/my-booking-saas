import test from 'node:test';
import assert from 'node:assert/strict';
import { advanceOfferSequence, createGoogleCalendarUrl, createIcsEvent, evaluateClosure, prepareHealthDeclaration, scheduleReviewRequest, validateBrandImage, validateSmartFillRules } from './tenPhaseDomains.mjs';

test('smart fill automation defaults disabled and validates bounds',()=>{
  assert.equal(validateSmartFillRules().valid,true);
  assert.equal(validateSmartFillRules().enabled,false);
  assert.equal(validateSmartFillRules({maxCustomers:0}).valid,false);
});

test('offer sequence advances and cancels outstanding offers when filled',()=>{
  assert.equal(advanceOfferSequence({rankings:[{customerId:'a',eligible:true},{customerId:'b',eligible:true}],cursor:0}).nextCustomerId,'a');
  const filled=advanceOfferSequence({offers:[{id:'offer-1',status:'accepted'},{id:'offer-2',status:'offered'}],rankings:[]});
  assert.equal(filled.outcome,'filled');
  assert.deepEqual(filled.cancelledOfferIds,['offer-2']);
});

test('calendar contracts generate Google URL and ICS without external activation',()=>{
  const google=createGoogleCalendarUrl({title:'תספורת',address:'הרצל 1',start:'2026-12-24T09:00:00+02:00',end:'2026-12-24T09:45:00+02:00'});
  assert.ok(google.startsWith('https://calendar.google.com/calendar/render?'));
  const ics=createIcsEvent({uid:'booking-1',title:'תספורת',address:'הרצל 1',start:'2026-12-24T09:00:00+02:00',end:'2026-12-24T09:45:00+02:00'});
  assert.ok(ics.includes('BEGIN:VCALENDAR')); assert.ok(ics.includes('DTSTART:'));
});

test('review requests require completion consent and prevent duplicates',()=>{
  assert.equal(scheduleReviewRequest({appointmentCompletedAt:null}).scheduled,false);
  assert.equal(scheduleReviewRequest({appointmentCompletedAt:'2026-12-24T10:00:00Z',consent:false}).scheduled,false);
  const scheduled=scheduleReviewRequest({appointmentCompletedAt:'2026-12-24T10:00:00Z',consent:true,duplicateKeys:['old'],idempotencyKey:'review-1'});
  assert.equal(scheduled.scheduled,true); assert.equal(scheduled.simulatedDelivery,true);
  assert.equal(scheduleReviewRequest({appointmentCompletedAt:'2026-12-24T10:00:00Z',consent:true,duplicateKeys:['review-1'],idempotencyKey:'review-1'}).reason,'DUPLICATE');
});

test('branding validates secure URLs image type and size',()=>{
  assert.equal(validateBrandImage({url:'https://cdn.example.test/logo.png',type:'image/png',sizeBytes:1000}).valid,true);
  assert.equal(validateBrandImage({url:'http://example.test/logo.png'}).reason,'HTTPS_REQUIRED');
  assert.equal(validateBrandImage({url:'https://example.test/logo.gif',type:'image/gif'}).reason,'INVALID_TYPE');
});

test('closure feature remains disabled by default and supports manual exceptions',()=>{
  assert.equal(evaluateClosure({localDate:'2026-12-24',isFriday:true,enabled:false,shabbatEnabled:true}).closed,false);
  assert.equal(evaluateClosure({localDate:'2026-12-25',isFriday:false,enabled:true,jewishHoliday:true,holidayEnabled:true}).closed,true);
  assert.equal(evaluateClosure({localDate:'2026-12-25',enabled:true,exceptionType:'open_override'}).closed,false);
});

test('health declarations stay disabled pending privacy approval',()=>{
  assert.equal(prepareHealthDeclaration({businessType:'beauty'}).liveCollection,false);
  const prepared=prepareHealthDeclaration({businessType:'wellness',enabled:true,template:'אישור בריאות',version:2,acknowledgment:false,signature:''});
  assert.equal(prepared.required,true); assert.equal(prepared.liveCollection,false); assert.equal(prepared.templateVersion,2);
});
