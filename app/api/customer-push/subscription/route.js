import { createHash } from 'node:crypto';
import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';
import { validatePushEndpoint } from '../../../../lib/webPushPolicy.mjs';

export const runtime = 'nodejs';

function json(body,status=200){return Response.json(body,{status,headers:{'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}})}

export async function POST(request){
  const parsed=await readMutationJson(request);
  if(parsed.error)return json({error:'Invalid request.'},400);
  const body=parsed.body||{};
  const token=typeof body.token==='string'?body.token:'';
  const waitlistToken=typeof body.waitlistToken==='string'?body.waitlistToken:'';
  const endpoint=body.subscription?.endpoint;
  const p256dh=body.subscription?.keys?.p256dh;
  const auth=body.subscription?.keys?.auth;
  const deviceName=typeof body.deviceName==='string'?body.deviceName.slice(0,80):null;
  if((!/^[0-9a-f]{64}$/i.test(token)&&!/^[0-9a-f]{64}$/i.test(waitlistToken))||typeof p256dh!== 'string'||typeof auth!== 'string'){
    return json({error:'Authorized management token required.'},401);
  }
  const endpointCheck=await validatePushEndpoint(endpoint);
  if(!endpointCheck.valid)return json({error:'Invalid notification endpoint.'},400);

  const hash=createHash('sha256').update(token||waitlistToken).digest('hex');
  try{
    let result;
    if(token){
      result=await queryBookingDatabase(
        'SELECT public.customer_push_subscription_upsert($1,$2,$3,$4,$5) AS subscription_id',
        [hash,endpoint,p256dh,auth,deviceName]
      );
    }else{
      result=await queryBookingDatabase(
        'SELECT public.customer_waitlist_push_subscription_upsert($1,$2,$3,$4,$5) AS subscription_id',
        [hash,endpoint,p256dh,auth,deviceName]
      );
    }
    const subscriptionId=result.rows[0]?.subscription_id;
    if(!subscriptionId)return json({error:'Authorized management token required.'},401);
    const response=json({subscriptionId,activated:true});
    const secure=process.env.NODE_ENV==='production'?'; Secure':'';
    response.headers.append('Set-Cookie',`mybooking_customer_push=${hash}; HttpOnly; SameSite=Lax; Path=/manage; Max-Age=2592000${secure}`);
    return response;
  }catch(error){
    if(error?.message?.includes('Authorized booking token required')||error?.message?.includes('Authorized waitlist token required')){
      return json({error:'Authorized management token required.'},401);
    }
    return json({error:'Notification subscription could not be saved.'},503);
  }
}

export async function DELETE(request){
  const parsed=await readMutationJson(request);
  if(parsed.error)return json({error:'Invalid request.'},400);
  const body=parsed.body||{};
  const token=typeof body.token==='string'?body.token:'';
  const endpoint=typeof body.endpoint==='string'?body.endpoint:'';
  if(!/^[0-9a-f]{64}$/i.test(token))return json({error:'Authorized management token required.'},401);
  const hash=createHash('sha256').update(token).digest('hex');
  try{
    const result=await queryBookingDatabase('SELECT public.customer_push_subscription_revoke($1,$2) AS revoked',[hash,endpoint]);
    return json({revoked:result.rows[0]?.revoked===true});
  }catch{return json({error:'Notification subscription could not be removed.'},503)}
}
