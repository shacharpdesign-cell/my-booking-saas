import { createClient } from '@supabase/supabase-js';

export const runtime='nodejs';

function json(body,status=200){return Response.json(body,{status,headers:{'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}})}

function bearer(request){const match=/^Bearer ([A-Za-z0-9._~-]+)$/.exec(request.headers.get('authorization')||'');return match?.[1]||null}

async function ownerContext(request){
  const token=bearer(request); const url=process.env.NEXT_PUBLIC_SUPABASE_URL; const anonKey=process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if(!token||!url||!anonKey)return {response:json({error:'Authentication required.'},401)};
  const supabase=createClient(url,anonKey,{auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false},global:{headers:{Authorization:`Bearer ${token}`}}});
  const {data:{user},error}=await supabase.auth.getUser(token); if(error||!user)return {response:json({error:'Authentication required.'},401)};
  return {supabase,user};
}

export async function GET(request){
  const context=await ownerContext(request); if(context.response)return context.response;
  const {data,error}=await context.supabase.rpc('whatsapp_owner_connection_status');
  if(error)return json({error:'WhatsApp connection status is unavailable.'},503);
  const connection=data?.[0]||null;
  const simulated=connection?.permission_status?.mode==='simulated';
  return json({connection:connection?{
    status:simulated?'awaiting_setup':connection.status,
    simulated,
    displayPhoneNumber:connection.display_phone_number||null,
    phoneNumberId:simulated?null:connection.phone_number_id||null,
    wabaId:simulated?null:connection.waba_id||null,
    permissionStatus:connection.permission_status||{},
    lastVerifiedAt:connection.last_verified_at||null,
    connectedAt:connection.connected_at||null,
    disconnectedAt:connection.disconnected_at||null,
    tokenExpiresAt:connection.token_expires_at||null,
  }:null,realDeliveryEnabled:process.env.META_WHATSAPP_REAL_DELIVERY_ENABLED==='true'});
}

export async function POST(request){
  const context=await ownerContext(request); if(context.response)return context.response;
  let body={}; try{body=await request.json()}catch{return json({error:'Invalid request.'},400)}
  const action=body?.action;
  if(action==='disconnect'){
    const {error}=await context.supabase.rpc('whatsapp_owner_disconnect');
    if(error)return json({error:'Unable to disconnect WhatsApp.'},503);
    await context.supabase.from('whatsapp_connection_audit').insert({profile_id:context.user.id,action:'disconnect',result:'simulated_or_server',details:{mode:'owner_action'}});
    return json({ok:true,connection:null});
  }
  if(action==='simulate_connect'){
    const now=new Date().toISOString();
    const {error}=await context.supabase.from('whatsapp_connections').upsert({profile_id:context.user.id,status:'connected',display_phone_number:'0545810415',permission_status:{mode:'simulated',verified:false,source:'local_only'},connected_at:now,disconnected_at:null,updated_at:now},{onConflict:'profile_id'});
    if(error)return json({error:'Local WhatsApp simulation could not be started.'},503);
    await context.supabase.from('whatsapp_connection_audit').insert({profile_id:context.user.id,action:'simulate_connect',result:'success',details:{mode:'simulated'}});
    return json({ok:true,simulated:true,connection:{status:'awaiting_setup',simulated:true,displayPhoneNumber:'0545810415',permissionStatus:{mode:'simulated',verified:false}}});
  }
  if(action==='start_embedded_signup'){
    return json({error:'Meta Embedded Signup is unavailable until a genuine Meta app and configuration are activated.',simulated:false},503);
  }
  return json({error:'Unsupported WhatsApp connection action.'},400);
}
