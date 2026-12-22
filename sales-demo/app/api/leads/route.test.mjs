import test from 'node:test';
import assert from 'node:assert/strict';

async function invokeRoute(body) {
  process.env.SALES_LEAD_ENDPOINT = '';
  const { POST } = await import('./route.js');
  return POST(new Request('http://localhost/api/leads',{ method:'POST', headers:{'content-type':'application/json'}, body:JSON.stringify(body) }));
}

test('lead route fails closed without configured delivery', async () => {
  const response = await invokeRoute({ fullName:'לקוח בדיקת לד', businessName:'עסק בדיקת לד', phone:'0500000000', industry:'barber', consent:true, startedAt:Date.now()-5000, website:'' });
  assert.equal(response.status,503);
  const data = await response.json();
  assert.match(data.error,/WhatsApp|מוגדרת|שליחת/);
});

test('lead route rejects honeypot and incomplete consent', async () => {
  const response = await invokeRoute({ fullName:'', businessName:'', phone:'', industry:'barber', consent:false, startedAt:Date.now()-5000, website:'spam.test' });
  assert.equal(response.status,400);
});
