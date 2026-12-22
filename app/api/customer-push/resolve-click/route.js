import { queryBookingDatabase } from '../../../../lib/bookingDatabase';

export const runtime='nodejs';

function json(body,status=200){
  return Response.json(body,{status,headers:{'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}});
}

export async function POST(request){
  let body;
  try{body=await request.json()}catch{return json({error:'Invalid request.'},400)}
  const subscriptionId=typeof body.subscriptionId==='string'?body.subscriptionId:'';
  if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(subscriptionId)){
    return json({error:'Invalid notification link.'},400);
  }
  const cookie=(request.headers.get('cookie')||'').split(';').map(value=>value.trim()).find(value=>value.startsWith('mybooking_customer_push='));
  const tokenHash=cookie?.slice('mybooking_customer_push='.length)||'';
  if(!/^[0-9a-f]{64}$/i.test(tokenHash))return json({error:'Secure management session required.'},401);

  try{
    const binding=await queryBookingDatabase(
      `SELECT profile_id,appointment_id,waitlist_request_id
       FROM public.customer_push_subscriptions
       WHERE id=$1 AND management_token_hash=$2 AND status='active' LIMIT 1`,
      [subscriptionId,tokenHash]
    );
    const subscription=binding.rows[0];
    if(!subscription)return json({error:'Secure management session required.'},401);

    if(subscription.appointment_id){
      const result=await queryBookingDatabase(
        'SELECT * FROM public.customer_appointment_management($1)',
        [tokenHash]
      );
      if(!result.rows[0])return json({error:'Secure management session required.'},404);
      return json({kind:'appointment',appointment:result.rows[0]});
    }

    const waitlist=await queryBookingDatabase(
      `SELECT id,status,expires_at,offered_at,accepted_at FROM public.booking_requests
       WHERE id=(SELECT waitlist_request_id FROM public.customer_push_subscriptions WHERE id=$1 AND management_token_hash=$2)
         AND status IN ('open','offered','accepted','fulfilled','expired') LIMIT 1`,
      [subscriptionId,tokenHash]
    );
    if(!waitlist.rows[0])return json({error:'Secure management session required.'},404);
    return json({kind:'waitlist',waitlist:waitlist.rows[0]});
  }catch{
    return json({error:'Secure notification link could not be resolved.'},503);
  }
}
