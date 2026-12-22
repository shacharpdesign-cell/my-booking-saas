export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request) {
  const contentLength = Number(request.headers.get('content-length') || 0);
  if (contentLength > 12_000) return json({ error:'הבקשה גדולה מדי.' }, 413);

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error:'פרטי הטופס אינם תקינים.' }, 400);
  }

  if (typeof body.website === 'string' && body.website.trim()) {
    return json({ error:'לא ניתן לשלוח את הבקשה.' }, 400);
  }

  const elapsed = Number(body.startedAt) ? Date.now() - Number(body.startedAt) : 0;
  if (elapsed >= 0 && elapsed < 2_500) return json({ error:'נא להשלים את הפרטים ולהמתין מספר שניות.' }, 429);

  const fullName = typeof body.fullName === 'string' ? body.fullName.trim().slice(0,120) : '';
  const businessName = typeof body.businessName === 'string' ? body.businessName.trim().slice(0,120) : '';
  const phone = typeof body.phone === 'string' ? body.phone.trim().slice(0,20) : '';
  const industry = typeof body.industry === 'string' ? body.industry : '';
  const phoneDigits = phone.replace(/[^0-9]/g,'');
  if (!fullName || !businessName || phoneDigits.length < 9 || body.consent !== true) {
    return json({ error:'נא להשלים את כל השדות ולהסכים ליצירת קשר.' }, 400);
  }

  const endpoint = process.env.SALES_LEAD_ENDPOINT;
  if (!endpoint) {
    return json({ error:'שליחת לידים אינה מוגדרת כרגע. ניתן לפנות אלינו ב-WhatsApp.' }, 503);
  }

  try {
    const headers = { 'content-type':'application/json' };
    if (process.env.SALES_LEAD_AUTH_TOKEN) headers.authorization = `Bearer ${process.env.SALES_LEAD_AUTH_TOKEN}`;
    const response = await fetch(endpoint, {
      method:'POST',
      headers,
      body:JSON.stringify({ fullName, businessName, phone, industry, consent:true, source:'standalone-sales-demo', submittedAt:new Date().toISOString() }),
      cache:'no-store',
    });
    if (!response.ok) return json({ error:'מנגנון הלידים לא הצליח לקבל את הפרטים כרגע.' }, 502);
    return json({ delivered:true });
  } catch {
    return json({ error:'לא ניתן לשלוח כרגע. ניתן לפנות אלינו ב-WhatsApp.' }, 502);
  }
}
