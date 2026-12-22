import { queryBookingDatabase } from '../../../../lib/bookingDatabase';
import { readMutationJson } from '../../../../lib/requestLimits.mjs';
import { SimulatedWhatsAppProvider, applyJobRetry } from '../../../../lib/notificationAutomation.mjs';
import { MetaWhatsAppCloudAdapter } from '../../../../lib/metaWhatsAppProvider.mjs';
import { sendWebPush } from '../../../../lib/webPush.mjs';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request) {
  if (process.env.PILOT_MAINTENANCE_MODE === 'true') {
    return json({ error: 'Notification scheduler is temporarily unavailable.' }, 503);
  }
  const configuredSecret = process.env.NOTIFICATION_SCHEDULER_SECRET;
  const suppliedSecret = request.headers.get('x-notification-scheduler-secret') || '';
  if (!configuredSecret || suppliedSecret !== configuredSecret) {
    return json({ error: 'Unauthorized scheduler request.' }, 401);
  }

  const parsed = await readMutationJson(request);
  if (parsed.error) return json({ error: 'Invalid scheduler payload.' }, 400);
  const body = parsed.body || {};
  const worker = typeof body.worker === 'string' ? body.worker.slice(0, 80) : 'local-notification-worker';
  const limit = Number.isInteger(body.limit) ? Math.min(Math.max(body.limit, 1), 100) : 10;

  try {
    const due = await queryBookingDatabase(
      'SELECT job_id,event_type,deduplication_key,payload,attempt_count FROM public.notification_scheduler_claim($1,$2)',
      [worker, limit],
    );

    const provider = new SimulatedWhatsAppProvider();
    const metaEnabled=process.env.META_WHATSAPP_REAL_DELIVERY_ENABLED==='true';
    const processed = [];
    for (const job of due.rows) {
      const details=await queryBookingDatabase(
        `SELECT j.profile_id,j.channel,j.payload,j.recipient_reference,c.status AS connection_status,c.phone_number_id,c.credential_reference,c.permission_status,
                t.status AS template_status
         FROM public.notification_jobs j
         LEFT JOIN public.whatsapp_connections c ON c.profile_id=j.profile_id
         LEFT JOIN public.whatsapp_templates t ON t.profile_id=j.profile_id AND t.name=j.payload->>'templateName'
         WHERE j.id=$1`,
        [job.job_id]
      );
      const detail=details.rows[0]||{};
      const wantsMeta=detail.channel==='whatsapp'||job.payload?.channel==='whatsapp'||detail.payload?.channel==='whatsapp';
      const wantsPush=detail.channel==='push'||job.payload?.channel==='push'||detail.payload?.channel==='push';
      const wantsCustomerPush=detail.channel==='customer_push'||job.payload?.channel==='customer_push'||detail.payload?.channel==='customer_push';
      if((wantsPush||wantsCustomerPush) && (process.env.PILOT_MAINTENANCE_MODE === 'true' || process.env.WEB_PUSH_EXTERNAL_DELIVERY_ENABLED !== 'true')) {
        await queryBookingDatabase(
          `UPDATE public.notification_jobs SET status='skipped',claimed_at=NULL,claimed_by=NULL,last_error='WEB_PUSH_EXTERNAL_DELIVERY_DISABLED',updated_at=clock_timestamp() WHERE id=$1`,
          [job.job_id]
        );
        processed.push({jobId:job.job_id,state:'skipped'});
        continue;
      }
      if(wantsMeta&&!metaEnabled){
        await queryBookingDatabase(
          `UPDATE public.notification_jobs SET status='skipped',claimed_at=NULL,claimed_by=NULL,last_error='META_REAL_DELIVERY_DISABLED',updated_at=clock_timestamp() WHERE id=$1`,
          [job.job_id]
        );
        processed.push({jobId:job.job_id,state:'skipped'});
        continue;
      }

      let result;
      if(wantsCustomerPush){
        const appointmentReference=detail.payload?.appointment_id||detail.recipientReference||job.recipient_reference;
        const waitlistReference=detail.payload?.offer_id ? detail.recipient_reference || null : null;
        const subscriptions=await queryBookingDatabase(
          `SELECT id,endpoint,p256dh,auth,appointment_id,waitlist_request_id
           FROM public.customer_push_subscriptions
           WHERE profile_id=$1 AND status='active'
             AND ($2::uuid IS NULL OR appointment_id=$2)
             AND ($3::uuid IS NULL OR waitlist_request_id=$3)
           LIMIT 100`,
          [detail.profile_id,appointmentReference||null,waitlistReference||null]
        );
        let sentCount=0;
        for(const subscription of subscriptions.rows){
          const pushResult=await sendWebPush({endpoint:subscription.endpoint,keys:{p256dh:subscription.p256dh,auth:subscription.auth}},{
            title:String(detail.payload?.title||'MyBooking'),
            body:String(detail.payload?.body||'עדכון לתור'),
            tag:String(job.deduplication_key||'mybooking-customer'),
            url:String(detail.payload?.url||'/manage'),
          });
          await queryBookingDatabase(
            `INSERT INTO public.customer_push_delivery_attempts(profile_id,subscription_id,notification_job_id,status,attempt_count,status_code,payload_hash,last_error)
             VALUES($1,$2,$3,$4,1,$5,$6,$7)`,
            [detail.profile_id,subscription.id,job.job_id,pushResult.status,pushResult.statusCode||null,job.deduplication_key,pushResult.error||null]
          );
          if(pushResult.status==='expired'){
            await queryBookingDatabase(`UPDATE public.customer_push_subscriptions SET status='expired',updated_at=clock_timestamp() WHERE id=$1`,[subscription.id]);
          }
          if(pushResult.status==='sent') sentCount+=1;
        }
        if(sentCount>0){
          await queryBookingDatabase(`UPDATE public.notification_jobs SET status='sent',provider='web_push',attempt_count=attempt_count+1,claimed_at=NULL,claimed_by=NULL,updated_at=clock_timestamp() WHERE id=$1`,[job.job_id]);
          processed.push({jobId:job.job_id,state:'sent'});
        }else{
          await queryBookingDatabase(`UPDATE public.notification_jobs SET status='failed',provider='web_push',attempt_count=attempt_count+1,claimed_at=NULL,claimed_by=NULL,last_error='NO_ACTIVE_CUSTOMER_PUSH_DELIVERY',updated_at=clock_timestamp() WHERE id=$1`,[job.job_id]);
          processed.push({jobId:job.job_id,state:'failed'});
        }
        continue;
      }
      if(wantsPush){
        const subscriptions=await queryBookingDatabase(
          `SELECT id,endpoint,p256dh,auth FROM public.owner_push_subscriptions
           WHERE profile_id=$1 AND status='active' LIMIT 50`,
          [detail.profile_id]
        );
        let sentCount=0;
        for(const subscription of subscriptions.rows){
          const pushResult=await sendWebPush({endpoint:subscription.endpoint,keys:{p256dh:subscription.p256dh,auth:subscription.auth}},{
            title:String(detail.payload?.title||'MyBooking'),
            body:String(detail.payload?.body||detail.payload?.message||'התראה חדשה'),
            tag:String(job.deduplication_key||'mybooking'),
            url:String(detail.payload?.url||'/panel'),
          });
          await queryBookingDatabase(
            `INSERT INTO public.push_delivery_attempts(profile_id,subscription_id,notification_job_id,payload_hash,status,attempt_count,status_code,last_error)
             VALUES($1,$2,$3,$4,$5,1,$6,$7)`,
            [detail.profile_id,subscription.id,job.job_id,job.deduplication_key,pushResult.status,pushResult.statusCode||null,pushResult.error||null]
          );
          if(pushResult.status==='expired'){
            await queryBookingDatabase(
              `UPDATE public.owner_push_subscriptions SET status='expired',updated_at=clock_timestamp() WHERE id=$1`,
              [subscription.id]
            );
          }
          if(pushResult.status==='sent') sentCount+=1;
        }
        if(sentCount>0){
          await queryBookingDatabase(
            `UPDATE public.notification_jobs SET status='sent',provider='web_push',attempt_count=attempt_count+1,claimed_at=NULL,claimed_by=NULL,updated_at=clock_timestamp() WHERE id=$1`,
            [job.job_id]
          );
          processed.push({jobId:job.job_id,state:'sent'});
        }else{
          await queryBookingDatabase(
            `UPDATE public.notification_jobs SET status='failed',provider='web_push',attempt_count=attempt_count+1,claimed_at=NULL,claimed_by=NULL,last_error='NO_ACTIVE_PUSH_DELIVERY',updated_at=clock_timestamp() WHERE id=$1`,
            [job.job_id]
          );
          processed.push({jobId:job.job_id,state:'failed'});
        }
        continue;
      }
      if(wantsMeta&&metaEnabled){
        const recipientPhone=detail.payload?.recipientPhone||detail.payload?.to;
        const templateName=detail.payload?.templateName;
        const languageCode=detail.payload?.languageCode||'he';
        const operationalConsent=detail.payload?.operationalConsent===true;
        const credentialReference=detail.credential_reference;
        const accessToken=credentialReference&&process.env[credentialReference];
        if(detail.connection_status!=='connected'||detail.template_status!=='approved'||!operationalConsent||!accessToken||!credentialReference){
          await queryBookingDatabase(
            `UPDATE public.notification_jobs SET status='cancelled',claimed_at=NULL,claimed_by=NULL,last_error='META_CONNECTION_CONSENT_TEMPLATE_OR_CREDENTIAL_INVALID',updated_at=clock_timestamp() WHERE id=$1`,
            [job.job_id]
          );
          processed.push({jobId:job.job_id,state:'cancelled'});
          continue;
        }
        const adapter=new MetaWhatsAppCloudAdapter({realDeliveryEnabled:true,graphApiVersion:process.env.META_GRAPH_API_VERSION||'',timeoutMs:Number(process.env.META_HTTP_TIMEOUT_MS||10000)});
        result=await adapter.sendTemplate({phoneNumberId:detail.phone_number_id,accessToken,recipientPhone,templateName,languageCode,components:detail.payload?.components||[]});
        if(result.state==='uncertain'){
          await queryBookingDatabase(
            `UPDATE public.notification_jobs SET status='processing',attempt_count=attempt_count+1,next_attempt_at=clock_timestamp()+interval '5 minutes',claimed_at=NULL,claimed_by=NULL,last_error=$2,updated_at=clock_timestamp() WHERE id=$1`,
            [job.job_id,result.errorCode]
          );
          processed.push({jobId:job.job_id,state:'processing'});
          continue;
        }
      }else{
        result=await provider.dispatch({ deduplicationKey: job.deduplication_key }, Number(job.attempt_count || 0) + 1);
      }
      if (result.ok) {
        if(wantsMeta&&metaEnabled){
          await queryBookingDatabase(
            `UPDATE public.notification_jobs
             SET status='sent',provider='whatsapp_cloud',provider_message_id=$2,
                 attempt_count=attempt_count+1,claimed_at=NULL,claimed_by=NULL,
                 updated_at=clock_timestamp()
             WHERE id=$1`,
            [job.job_id,result.providerMessageId]
          );
          await queryBookingDatabase(
            `INSERT INTO public.whatsapp_usage(profile_id,job_id,provider_message_id,channel,category,template_name,delivery_state,recipient_kind,recipient_reference_hash)
             SELECT profile_id,$2, $3,'whatsapp',COALESCE(event_type,'notification'),payload->>'templateName','submitted','customer',md5(COALESCE(recipient_reference,''))
             FROM public.notification_jobs WHERE id=$1`,
            [job.job_id,result.providerMessageId,job.job_id]
          );
          processed.push({jobId:job.job_id,state:'submitted'});
          continue;
        }
        await queryBookingDatabase(
          `UPDATE public.notification_jobs
           SET status='simulated',provider='simulated',provider_message_id=$2,
               attempt_count=attempt_count+1,claimed_at=NULL,claimed_by=NULL,
               updated_at=clock_timestamp()
           WHERE id=$1`,
          [job.job_id, result.providerMessageId],
        );
        await queryBookingDatabase(
          `INSERT INTO public.notification_usage(profile_id,channel,category,delivery_state,message_count,estimated_cost_minor,currency)
           SELECT profile_id,channel,COALESCE(event_type,'notification'),'simulated',1,0,'ILS'
           FROM public.notification_jobs WHERE id=$1`,
          [job.job_id],
        );
        processed.push({ jobId:job.job_id, state:'simulated' });
      } else {
        const retry = await queryBookingDatabase(
          `SELECT attempt_count FROM public.notification_jobs WHERE id=$1`,
          [job.job_id],
        );
        const next = applyJobRetry({ attemptCount:Number(retry.rows[0]?.attempt_count || 0) }, new Date(), 5);
        await queryBookingDatabase(
          `UPDATE public.notification_jobs
           SET status=$2,attempt_count=$3,next_attempt_at=$4,last_error=$5,
               claimed_at=NULL,claimed_by=NULL,updated_at=clock_timestamp()
           WHERE id=$1`,
          [job.job_id, next.status, next.attemptCount, next.nextAttemptAt, next.lastError],
        );
        processed.push({ jobId:job.job_id, state:next.status });
      }
    }

    return json({ processed, claimed:due.rows.length, provider:'simulated' });
  } catch {
    return json({ error: 'Notification scheduler processing failed.' }, 503);
  }
}
