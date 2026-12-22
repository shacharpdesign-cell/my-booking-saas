import test from 'node:test';
import assert from 'node:assert/strict';
import { appendSyntheticNotification, createSyntheticBusinessData, calculateSyntheticMetrics, enrichSeedBusinesses } from './syntheticData.mjs';

const now = new Date('2026-12-21T12:00:00Z');
const businesses = [
  { id:'b-barber', template:'barber', type:'barber', services:[{id:'barber-1',name:'תספורת',duration:45,price:180}] },
  { id:'b-beauty', template:'beauty', type:'beauty', services:[{id:'beauty-1',name:'טיפול פנים',duration:60,price:360}] },
  { id:'b-wellness', template:'wellness', type:'wellness', services:[{id:'wellness-1',name:'דיקור',duration:60,price:280}] },
  { id:'b-fit', template:'fit', type:'trainer', services:[{id:'fit-1',name:'Power',duration:50,price:180}] },
];

test('synthetic datasets are deterministic and populated by industry', () => {
  const expected = { barber:180, beauty:120, wellness:95, fit:150 };
  for (const business of businesses) {
    const first = createSyntheticBusinessData(business, now);
    const second = createSyntheticBusinessData(business, now);
    assert.deepEqual(first.appointments, second.appointments);
    assert.equal(first.customerCount, expected[business.template]);
    assert.ok(first.appointments.length > 200);
    assert.ok(first.waitlistCustomers.length > 0);
    assert.ok(first.notifications.some((item) => item.read));
    assert.ok(first.notifications.some((item) => !item.read));
  }
});

test('dashboard metrics are derived from appointment records', () => {
  for (const business of enrichSeedBusinesses(businesses, now)) {
    const metrics = calculateSyntheticMetrics(business);
    assert.equal(metrics.customerCount, business.syntheticData.customers.length);
    assert.equal(metrics.cancelledCount, business.syntheticData.appointments.filter((item) => item.status === 'cancelled').length);
    assert.equal(metrics.waitlistCount, business.syntheticData.waitlistCustomers.length);
    assert.equal(metrics.unreadNotifications, business.syntheticData.notifications.filter((item) => !item.read).length);
    assert.equal(metrics.estimatedRevenue, business.syntheticData.appointments.filter((item) => item.status === 'completed').reduce((sum, item) => sum + item.price, 0));
  }
});

test('notification events separate read and action status and are deduplicated', () => {
  const business = enrichSeedBusinesses([businesses[0]], now)[0];
  assert.ok(business.syntheticData.notifications.every((item)=>Object.hasOwn(item,'read')&&Object.hasOwn(item,'actionStatus')));
  const once = appendSyntheticNotification(business,{id:'test-event-1',type:'new_booking',title:'תור חדש',detail:'לקוח בדמו',createdAt:'2026-12-21T12:00:00Z',priority:'high',actionStatus:'open'});
  const twice = appendSyntheticNotification(once,{id:'test-event-1',type:'new_booking',title:'תור חדש',detail:'לקוח בדמו',createdAt:'2026-12-21T12:00:00Z',priority:'high',actionStatus:'open'});
  assert.equal(twice.syntheticData.notifications.filter((item)=>item.id==='test-event-1').length,1);
  assert.equal(twice.syntheticData.notifications[0].read,false);
});

test('fitness capacity has full and partial classes and deterministic participant lists', () => {
  const business = enrichSeedBusinesses([businesses[3]], now)[0];
  assert.ok(business.syntheticData.fitSessions.some((session) => session.occupied === session.capacity));
  assert.ok(business.syntheticData.fitSessions.some((session) => session.occupied < session.capacity));
  assert.ok(business.syntheticData.fitSessions.some((session) => session.waitlist.length > 0));
  for (const session of business.syntheticData.fitSessions) {
    assert.ok(session.occupied <= session.capacity);
    assert.equal(session.participants.length >= session.occupied, true);
  }
});
