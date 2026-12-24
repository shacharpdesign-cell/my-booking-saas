import { createClient } from '@supabase/supabase-js';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request) {
  const parsed = await readMutationJson(request);
  if (parsed.error === 'payload-too-large') return json({ error: 'בקשה גדולה מדי.' }, 413);
  if (parsed.error) return json({ error: 'פרטי ההשלמה אינם תקינים.' }, 400);

  const authorization = request.headers.get('authorization') || '';
  const match = /^Bearer ([A-Za-z0-9._~-]+)$/.exec(authorization);
  if (!match) return json({ error: 'Authentication required.' }, 401);

  const pending = parsed.body?.bookingSignup;
  const draft = parsed.body?.onboarding_draft || pending?.onboarding_draft || null;
  const name = typeof pending?.business_name === 'string' ? pending.business_name.trim() : '';
  const slug = typeof pending?.slug === 'string' ? pending.slug.trim().toLowerCase() : '';
  const type = pending?.business_type;
  if (name.length < 2 || name.length > 120
      || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug) || slug.length > 63
      || !['barber', 'beauty', 'trainer', 'wellness'].includes(type)) {
    return json({ error: 'פרטי פתיחת העסק אינם תקינים.' }, 400);
  }

  try {
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
    const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
    if (!url || !anonKey) return json({ error: 'שירות ההרשמה אינו מוגדר.' }, 503);
    const supabase = createClient(url, anonKey, {
      auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
      global: { headers: { Authorization: `Bearer ${match[1]}` } },
    });
    const { data: { user }, error: authError } = await supabase.auth.getUser(match[1]);
    if (authError || !user) return json({ error: 'Authentication required.' }, 401);

    const { data: completed, error: completionError } = await supabase.rpc('complete_owner_onboarding', {
      p_business_name:name,
      p_slug:slug,
      p_business_type:type,
    });
    if (completionError) {
      console.error('owner_onboarding_rpc_failed', { code:completionError.code || null, message:completionError.message || null });
      return json({ error: 'פתיחת העסק לא הושלמה.' }, 409);
    }
    if (completed !== true) return json({ error: 'פתיחת העסק לא הושלמה.' }, 409);

    if (draft && typeof draft === 'object') {
      const workingDays = Array.isArray(draft.workingDays) ? draft.workingDays.map(Number).filter(day => day>=0&&day<=6) : [0,1,2,3,4,5];
      const weeklyHours = Object.fromEntries(Array.from({length:7},(_,day)=>[String(day),{
        is_open:workingDays.includes(day),
        start:draft.startTime||'09:00',
        end:draft.endTime||'18:00',
        intervals:workingDays.includes(day)?[{start:draft.startTime||'09:00',end:draft.endTime||'18:00'}]:[],
      }]));

      const profileUpdate = await supabase.from('profiles').update({
        address:typeof draft.address==='string'?draft.address.trim().slice(0,300):null,
        phone:typeof draft.phone==='string'?draft.phone.trim().slice(0,30):null,
        weekly_hours:weeklyHours,
      }).eq('id',user.id).select('id').single();
      if (profileUpdate.error) return json({ error:'פרטי העסק נשמרו אך הגדרות ההשלמה לא הושלמו.' },409);

      const services = Array.isArray(draft.services) ? draft.services.slice(0,20) : [];
      for (const service of services) {
        const name=typeof service.name==='string'?service.name.trim():'';
        const duration=Number(service.duration); const price=Number(service.price);
        if(!name||name.length>120||!Number.isInteger(duration)||duration<=0||duration>480||!Number.isFinite(price)||price<0) continue;
        const existing=await supabase.from('services').select('id').eq('profile_id',user.id).eq('name',name).limit(1).maybeSingle();
        if(existing.data?.id){
          await supabase.from('services').update({duration_minutes:duration,price,is_active:true}).eq('id',existing.data.id).eq('profile_id',user.id);
        }else{
          await supabase.from('services').insert({profile_id:user.id,name,duration_minutes:duration,price,is_active:true});
        }
      }

      await supabase.from('booking_policies').upsert({profile_id:user.id,lead_time_minutes:0,advance_booking_days:90,buffer_minutes:0,reschedule_notice_hours:24},{onConflict:'profile_id'});

      const templateId=typeof draft.templateId==='string'?draft.templateId:'';
      await supabase.from('appearance_settings').upsert({profile_id:user.id,draft_template_id:templateId||null,template_id:templateId||null,accent_color:null,published_at:templateId?new Date().toISOString():null},{onConflict:'profile_id'});

      await supabase.from('onboarding_progress').upsert({
        profile_id:user.id,business_type_done:true,business_info_done:true,services_done:true,hours_done:true,cancellation_done:true,appearance_done:Boolean(templateId),branding_done:false,preview_done:Boolean(templateId),sharing_done:true,
        wizard_draft:draft,wizard_step:4,completed_at:new Date().toISOString(),
      },{onConflict:'profile_id'});
    }

    return json({ completed: true });

  } catch {
    return json({ error: 'שירות פתיחת העסק אינו זמין כרגע.' }, 503);
  }
}
