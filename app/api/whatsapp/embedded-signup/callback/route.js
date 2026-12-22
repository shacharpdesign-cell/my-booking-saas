import { createHash } from 'node:crypto';
import { createClient } from '@supabase/supabase-js';

export const runtime='nodejs';

function json(body,status=200){return Response.json(body,{status,headers:{'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}})}

export async function GET(request){
  const url=new URL(request.url);
  const code=url.searchParams.get('code');
  const state=url.searchParams.get('state');
  if(!code||!state)return json({error:'Invalid or cancelled Embedded Signup callback.'},400);

  const realExchangeEnabled=process.env.META_WHATSAPP_REAL_DELIVERY_ENABLED==='true'
    && Boolean(process.env.META_APP_ID)
    && Boolean(process.env.META_APP_SECRET)
    && Boolean(process.env.META_WHATSAPP_CONFIG_ID);
  if(!realExchangeEnabled)return json({error:'Meta Embedded Signup is unavailable until genuine app configuration is activated.'},503);

  const stateHash=createHash('sha256').update(state).digest('hex');
  const supabaseUrl=process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey=process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  const authorization=request.headers.get('authorization')||'';
  const match=/^Bearer ([A-Za-z0-9._~-]+)$/.exec(authorization);
  if(!supabaseUrl||!anonKey||!match)return json({error:'Authentication required.'},401);
  const supabase=createClient(supabaseUrl,anonKey,{auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false},global:{headers:{Authorization:`Bearer ${match[1]}`}}});
  const {data:{user},error:authError}=await supabase.auth.getUser(match[1]);
  if(authError||!user)return json({error:'Authentication required.'},401);

  const {data:sessions,error:sessionError}=await supabase.from('whatsapp_embedded_signup_sessions').select('id,status,expires_at').eq('profile_id',user.id).eq('state_token_hash',stateHash).maybeSingle();
  if(sessionError||!sessions)return json({error:'Invalid or expired signup state.'},400);
  if(sessions.status!=='pending'||new Date(sessions.expires_at).getTime()<Date.now())return json({error:'Signup state is expired or already used.'},409);

  return json({error:'The real authorization-code exchange boundary is not activated in this deployment.'},503);
}
