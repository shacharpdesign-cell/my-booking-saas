import { NextResponse } from 'next/server';

const maintenancePage = `<!doctype html>
<html lang="he" dir="rtl">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <meta name="robots" content="noindex, nofollow" />
    <title>האתר בתחזוקה</title>
    <style>
      :root { color-scheme: light; font-family: Arial, sans-serif; background: #f7f2ee; color: #38252b; }
      body { min-height: 100svh; margin: 0; display: grid; place-items: center; padding: 24px; box-sizing: border-box; }
      main { width: min(100%, 420px); padding: 32px 24px; border: 1px solid #eadbd2; border-radius: 16px; background: #fffdfa; text-align: center; box-shadow: 0 18px 46px rgba(69,32,43,.1); }
      h1 { margin: 0; font-size: 22px; color: #4c2031; }
      p { margin: 12px 0 0; color: #806d70; font-size: 14px; line-height: 1.7; }
    </style>
  </head>
  <body><main><h1>חוזרים אליכם בקרוב</h1><p>המערכת בתחזוקה קצרה. נסו שוב בעוד מספר דקות.</p></main></body>
</html>`;

export function proxy(request) {
  if (process.env.PILOT_MAINTENANCE_MODE !== 'true') return NextResponse.next();

  const headers = {
    'Cache-Control': 'no-store, max-age=0',
    'Retry-After': '300',
    'Referrer-Policy': 'no-referrer',
  };
  if (request.nextUrl.pathname.startsWith('/api/')) {
    return NextResponse.json({ error: 'The pilot is temporarily unavailable.' }, { status: 503, headers });
  }
  return new NextResponse(maintenancePage, {
    status: 503,
    headers: { ...headers, 'Content-Type': 'text/html; charset=utf-8' },
  });
}

export const config = {
  matcher: ['/((?!_next/static|_next/image|favicon.ico).*)'],
};