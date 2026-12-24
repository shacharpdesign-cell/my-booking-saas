import test from 'node:test';
import assert from 'node:assert/strict';
import { createMockGoogleOAuth, exchangeMockGoogleCode, listMockGoogleCalendars, createMockCalendarEvent, reconcileMockBusyPeriods } from './googleCalendarMock.mjs';

test('mock Google OAuth and token exchange remain simulated',()=>{
  const oauth=createMockGoogleOAuth({state:'secure-state'}); assert.equal(oauth.simulated,true); assert.ok(oauth.authorizationUrl.includes('mode=simulation'));
  const token=exchangeMockGoogleCode('code-12345'); assert.equal(token.encryptedStorageOnly,true); assert.equal(token.simulated,true);
});

test('mock calendar event mapping and busy reconciliation are privacy safe',()=>{
  const calendars=listMockGoogleCalendars(); assert.ok(calendars.some(item=>item.timeZone==='Asia/Jerusalem'));
  const event=createMockCalendarEvent({appointmentId:'apt-1',title:'תספורת',start:'2026-12-29T14:30:00+02:00',end:'2026-12-29T15:15:00+02:00'}); assert.equal(event.appointmentId,'apt-1'); assert.equal(event.synchronized,false);
  const busy=reconcileMockBusyPeriods([{dateKey:'2026-12-29',status:'busy',start:'2026-12-29T10:00:00+02:00',end:'2026-12-29T11:00:00+02:00'}],'2026-12-29'); assert.equal(busy.length,1); assert.equal(busy[0].blocksMyBooking,true);
});
