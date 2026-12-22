import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { normalizeMetaWebhookEvent, verifyMetaWebhookSignature } from '../../../../lib/metaWebhook.mjs';

export const runtime='nodejs';

function json(body,status=200){return Response.json(body,{status,headers:{'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}})}

export async function GET(request){
  const url=new URL(request.url);
  const mode=url.searchParams.get('hub.mode');
  const token=url.searchParams.get('hub.verify_token');
  const challenge=url.searchParams.get('hub.challenge');
  const verifyToken=process.env.META_WHATSAPP_WEBHOOK_VERIFY_TOKEN;
  if(mode!=='subscribe'||!verifyToken||token!==verifyToken||!challenge)return json({error:'Webhook verification failed.'},403);
  return new Response(challenge,{status:200,headers:{'Content-Type':'text/plain','Cache-Control':'no-store'}});
}

export async function POST(request){
  const appSecret=process.env.META_APP_SECRET;
  if(!appSecret)return json({error:'WhatsApp webhook verification is not configured.'},503);
  const raw=await request.text();
  const signature=request.headers.get('x-hub-signature-256')||'';
  if(!verifyMetaWebhookSignature({rawBody:Buffer.from(raw,'utf8'),signatureHeader:signature,appSecret}))return json({error:'Invalid webhook signature.'},403);

  let payload={}; try{payload=JSON.parse(raw)}catch{return json({error:'Invalid webhook payload.'},400)}
  if(payload?.object!=='whatsapp_business_account')return json({error:'Unsupported webhook object.'},400);

  const events=normalizeMetaWebhookEvent(payload);
  const processed=[];
  try {
    for(const event of events){
      const payloadHash=createHash('sha256').update(raw).digest('hex');
      const result=await queryBookingDatabase(
        'SELECT public.whatsapp_process_webhook_event($1,$2,$3,$4,$5,$6,$7) AS result_code',
        [event.deduplicationKey,event.wabaId,event.phoneNumberId,event.providerMessageId,event.eventType,event.status,payloadHash]
      );
      processed.push(result.rows[0]?.result_code||'UNKNOWN');
    }
  } catch {
    return json({error:'Webhook event could not be processed.'},503);
  }
  return json({received:true,processed});
}
