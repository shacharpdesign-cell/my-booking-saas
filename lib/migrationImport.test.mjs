import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeIsraeliPhoneForImport, parseCsvRows, validateAppointmentImport, validateCustomerImport } from './migrationImport.mjs';

test('CSV customer import normalizes Israeli phones and rejects duplicates',()=>{
  const csv='שם,טלפון\nדוד כהן,050-1234567\nנועה לוי,972501234568\nדוד כהן,0501234567';
  const result=validateCustomerImport(csv,['+972501234568']);
  assert.equal(normalizeIsraeliPhoneForImport('050-1234567'),'+972501234567');
  assert.equal(result.preview.length,3);
  assert.equal(result.preview[0].reason,null);
  assert.equal(result.preview[1].reason,'DUPLICATE');
  assert.equal(result.preview[2].reason,'DUPLICATE');
});

test('CSV parser supports quoted commas',()=>{assert.deepEqual(parseCsvRows('שם,טלפון\n"כהן, דוד",0501234567'),[['שם','טלפון'],['כהן, דוד','0501234567']]);});

test('appointment import rejects invalid time and overlap duplicates',()=>{
  const result=validateAppointmentImport([
    {profileId:'p1',customerName:'A',phone:'+972501111111',serviceId:'s1',startTime:'2027-01-01T10:00:00+02:00',endTime:'2027-01-01T10:45:00+02:00'},
    {profileId:'p1',customerName:'B',phone:'+972502222222',serviceId:'s1',startTime:'2027-01-01T10:00:00+02:00',endTime:'2027-01-01T10:45:00+02:00'},
    {profileId:'p1',customerName:'C',phone:'+972503333333',serviceId:'s1',startTime:'bad',endTime:'bad'}
  ]);
  assert.equal(result[0].reason,null);
  assert.equal(result[1].reason,'CONFLICT');
  assert.equal(result[2].reason,'INVALID_TIME');
});
