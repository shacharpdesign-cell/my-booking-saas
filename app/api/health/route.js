export const runtime = 'nodejs';

export function GET() {
  return Response.json({ status:'ok', pilotWrites:'database-gate-controlled', timestamp:new Date().toISOString() }, {
    status:200,
    headers:{ 'Cache-Control':'no-store', 'Referrer-Policy':'no-referrer' },
  });
}

export async function POST() {
  return Response.json({ error:'Morning webhooks use /api/morning-webhook.' }, { status:404 });
}
