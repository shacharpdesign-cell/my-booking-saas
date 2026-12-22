import test from 'node:test';
import assert from 'node:assert/strict';
import { rankBarberCustomer, rankBarberCustomers } from './barberSmartFill.mjs';

test('preferred weekday and hour receive behavioral scores', () => {
  const candidate={customerId:'a',completedCount:8,cancelledCount:1,dominantWeekday:3,dominantHour:10,averageIntervalDays:21,lastCompletedAt:'2026-10-01T12:00:00Z',serviceDiversity:1,waitlistConsent:true};
  const result=rankBarberCustomer(candidate,{weekday:3,hour:10,now:new Date('2026-10-20T12:00:00Z')});
  assert.equal(result.weekdayScore,25);
  assert.equal(result.hourScore,20);
  assert.equal(result.waitlistScore,5);
  assert.ok(result.score>80);
});

test('cancelled slot on another weekday reduces weekday fit', () => {
  const candidate={customerId:'a',completedCount:8,cancelledCount:1,dominantWeekday:3,dominantHour:10,averageIntervalDays:21,lastCompletedAt:'2026-10-01T12:00:00Z',serviceDiversity:1,waitlistConsent:true};
  const monday=rankBarberCustomer(candidate,{weekday:1,hour:10,now:new Date('2026-10-20T12:00:00Z')});
  const wednesday=rankBarberCustomer(candidate,{weekday:3,hour:10,now:new Date('2026-10-20T12:00:00Z')});
  assert.ok(wednesday.weekdayScore>monday.weekdayScore);
});

test('ranking returns exactly five customers with deterministic order', () => {
  const candidates=Array.from({length:180},(_,index)=>({
    customerId:`customer-${index}`,
    completedCount:1+(index%12),cancelledCount:index%5,
    dominantWeekday:(index%7)+1,dominantHour:8+(index%10),
    averageIntervalDays:14+(index%35),lastCompletedAt:`2026-${String(8+(index%3)).padStart(2,'0')}-01T12:00:00Z`,
    serviceDiversity:1+(index%3),waitlistConsent:index%4===0,
  }));
  const ranked=rankBarberCustomers(candidates,{weekday:3,hour:10,now:new Date('2026-12-22T12:00:00Z'),limit:5});
  assert.equal(ranked.length,5);
  assert.ok(ranked.every((item,index)=>index===0||ranked[index-1].score>=item.score));
});

test('no completed history does not receive a behavioral ranking', () => {
  const result=rankBarberCustomer({customerId:'new',completedCount:0,cancelledCount:0,dominantWeekday:null,dominantHour:null,averageIntervalDays:null,lastCompletedAt:null,serviceDiversity:0,waitlistConsent:false},{weekday:3,hour:10,now:new Date('2026-12-22T12:00:00Z')});
  assert.equal(result.eligible,false);
});

test('service preference, predicted visit and no-shows affect suitability', () => {
  const candidate={customerId:'service',completedCount:8,cancelledCount:1,noShowCount:1,dominantWeekday:3,dominantHour:10,preferredServiceId:'svc-hair',averageIntervalDays:21,lastCompletedAt:'2026-10-01T12:00:00Z',serviceDiversity:1,waitlistConsent:true,communicationConsent:true,existingUpcomingConflict:false};
  const matching=rankBarberCustomer(candidate,{weekday:3,hour:10,serviceId:'svc-hair',now:'2026-10-20T12:00:00Z',requireCommunicationConsent:true});
  const different=rankBarberCustomer(candidate,{weekday:3,hour:10,serviceId:'svc-beard',now:'2026-10-20T12:00:00Z',requireCommunicationConsent:true});
  assert.ok(matching.serviceScore>different.serviceScore);
  assert.ok(matching.nextVisitScore>0);
  assert.ok(matching.noShowScore>=0);
});

test('missing communication consent and existing bookings are excluded', () => {
  const base={customerId:'guard',completedCount:5,cancelledCount:0,noShowCount:0,dominantWeekday:3,dominantHour:10,averageIntervalDays:21,lastCompletedAt:'2026-10-01T12:00:00Z',serviceDiversity:1,waitlistConsent:true,communicationConsent:false,existingUpcomingConflict:false};
  const noConsent=rankBarberCustomer(base,{weekday:3,hour:10,now:'2026-10-20T12:00:00Z',requireCommunicationConsent:true});
  assert.equal(noConsent.eligible,false);
  const conflict=rankBarberCustomer({...base,communicationConsent:true,existingUpcomingConflict:true},{weekday:3,hour:10,now:'2026-10-20T12:00:00Z',requireCommunicationConsent:true});
  assert.equal(conflict.eligible,false);
});

test('cancellation frequency reduces score and waitlist consent increases it', () => {
  const base={customerId:'a',completedCount:6,cancelledCount:0,dominantWeekday:3,dominantHour:10,averageIntervalDays:21,lastCompletedAt:'2026-10-01T12:00:00Z',serviceDiversity:1,waitlistConsent:false};
  const cancelledOnly={...base,cancelledCount:5,waitlistConsent:false};
  const consentOnly={...base,cancelledCount:0,waitlistConsent:true};
  const baseResult=rankBarberCustomer(base,{weekday:3,hour:10,now:new Date('2026-12-22T12:00:00Z')});
  const cancelledResult=rankBarberCustomer(cancelledOnly,{weekday:3,hour:10,now:new Date('2026-12-22T12:00:00Z')});
  const consentResult=rankBarberCustomer(consentOnly,{weekday:3,hour:10,now:new Date('2026-12-22T12:00:00Z')});
  assert.ok(cancelledResult.cancellationScore<baseResult.cancellationScore);
  assert.equal(cancelledResult.waitlistScore,0);
  assert.ok(consentResult.waitlistScore>baseResult.waitlistScore);
  assert.equal(consentResult.waitlistScore,5);
});
