import { getVapidPublicKey, isWebPushConfigured } from '../../../../lib/webPush.mjs';

export const runtime = 'nodejs';

export async function GET() {
  return Response.json(
    {
      configured: isWebPushConfigured(),
      publicKey: getVapidPublicKey(),
    },
    { headers: { 'Cache-Control': 'no-store' } },
  );
}
