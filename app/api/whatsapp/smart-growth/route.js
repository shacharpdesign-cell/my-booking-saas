import { createClient } from '@supabase/supabase-js';
import { createHash } from 'node:crypto';

export const runtime='nodejs';

function json(body,status=200){return Response.json(body,{status,headers:{'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}})}

export async function POST(request){
  const match=/^Bearer ([A-Za-z0-9._~-]+)$/.exec(request.headers.get('authorization')||'');
  const url=process.env.NEXT_PUBLIC_SUPABASE_URL; const anonKey=process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if(!match||!url||!anonKey)return json({error:'Authentication required.'},401);
  const supabase=createClient(url,anonKey,{auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false},global:{headers:{Authorization:`Bearer ${match[1]}`}}});
  const {data:{user},error:authError}=await supabase.auth.getUser(match[1]);
  if(authError||!user)return json({error:'Authentication required.'},401);

  let body={}; try{body=await request.json()}catch{return json({error:'Invalid request.'},400)}
  const opportunityId=typeof body.opportunityId==='string'?body.opportunityId:'';
  const recipientReference=typeof body.recipientReference==='string'?body.recipientReference.trim().slice(0,200):'';
  if(!opportunityId)return json({error:'Opportunity is required.'},400);
  if(!recipientReference)return json({error:'Recipient reference is required for an approved communication action.'},400);

  const {data:opportunity,error:opportunityError}=await supabase.from('smart_fill_opportunities').select('id,profile_id,opportunity_status,expires_at,opportunity_type').eq('id',opportunityId).maybeSingle();
  if(opportunityError||!opportunity||opportunity.profile_id!==user.id)return json({error:'Opportunity unavailable.'},404);
  if(opportunity.opportunity_status==='dismissed'||opportunity.opportunity_status==='completed'||(opportunity.expires_at&&new Date(opportunity.expires_at).getTime()<Date.now()))return json({error:'The opportunity is stale or completed.'},409);

  const {data:preferences}=await supabase.from('communication_preferences').select('smart_growth_consent,marketing_opt_out,promotional_consent').eq('profile_id',user.id).maybeSingle();
  if(preferences?.marketing_opt_out||preferences?.smart_growth_consent!==true||preferences?.promotional_consent!==true)return json({error:'Smart Growth communication consent is missing or opted out.'},409);

  const recipientHash=recipientReference?createHash('sha256').update(recipientReference).digest('hex'):null;
  const staleOfferHash=createHash('sha256').update(`${opportunity.id}:${opportunity.opportunity_status}:${opportunity.expires_at||''}`).digest('hex');
  const {error}=await supabase.from('whatsapp_smart_growth_actions').upsert({profile_id:user.id,opportunity_id:opportunityId,recipient_reference:recipientReference||null,recipient_reference_hash:recipientHash,status:'approved',stale_offer_hash:staleOfferHash,opted_out:false},{onConflict:'profile_id,opportunity_id,recipient_reference_hash'});
  if(error)return json({error:'Could not approve the communication action.'},503);
  return json({ok:true,status:'approved',provider:'disabled',deliveryState:'not_submitted'});
}
