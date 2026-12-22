import crypto from 'node:crypto';
import { getSupabaseAdmin } from '../../../lib/supabaseAdmin.js';
import { verifyMorningWebhookSignature } from '../../../lib/morningProvider.mjs';

export const runtime = 'nodejs';

export async function POST(request) {
  const rawBuffer = Buffer.from(await request.arrayBuffer());
  const secret = process.env.MORNING_WEBHOOK_SECRET || '';
  const signature = request.headers.get('x-webhook-signature') || '';
  const topic = request.headers.get('x-webhook-topic') || '';
  const deliveryId = request.headers.get('x-webhook-delivery-id') || '';
  const eventId = request.headers.get('x-correlation-id') || '';
  if (!secret) return Response.json({ error:'Webhook verification is not configured.' }, { status:503 });
  if (!verifyMorningWebhookSignature(rawBuffer, signature, secret)) {
    return Response.json({ error:'Unverifiable webhook.' }, { status:401 });
  }

  let payload;
  try { payload = JSON.parse(rawBuffer.toString('utf8')); } catch {
    return Response.json({ error:'Invalid webhook payload.' }, { status:400 });
  }

  const environment = process.env.MORNING_ENVIRONMENT === 'production' ? 'production' : 'sandbox';
  const supabase = getSupabaseAdmin();
  if (deliveryId) {
    const { data:existing } = await supabase.from('billing_webhook_events').select('id').eq('provider','morning').eq('provider_delivery_id',deliveryId).maybeSingle();
    if (existing) return Response.json({ duplicate:true }, { status:200 });
  }

  const payloadHash = crypto.createHash('sha256').update(rawBuffer).digest('hex');
  const { data:event, error:insertError } = await supabase.from('billing_webhook_events').insert({
    provider:'morning',provider_delivery_id:deliveryId||null,provider_event_id:eventId||payload.id||null,
    topic:topic||'unknown',environment,signature_verified:true,processing_status:'received',payload_hash:payloadHash,
  }).select('id').maybeSingle();
  if (insertError) return Response.json({ error:'Webhook could not be recorded.' }, { status:503 });

  if (topic === 'payment/received') {
    const custom = payload.custom;
    const profileId = typeof custom === 'string' ? custom : custom?.profileId;
    const period = typeof custom === 'object' ? custom?.billingPeriod : null;
    const providerPaymentId = payload.transactionId || payload.id || null;
    if (profileId && /^[-0-9a-f]{36}$/i.test(profileId) && providerPaymentId) {
      const amountMinor = Number.isFinite(payload.total) ? Math.round(payload.total*100) : 0;
      const { data:payment } = await supabase.from('payment_transactions').select('id').eq('profile_id',profileId).eq('provider_transaction_id',providerPaymentId).maybeSingle();
      if (payment) {
        await supabase.from('payment_transactions').update({ status:'captured',is_verified:true,provider_event_id:deliveryId||eventId||payload.id||null,billing_period:period }).eq('id',payment.id);
        await supabase.from('billing_payment_attempts').update({ status:'verified',updated_at:new Date().toISOString() }).eq('payment_transaction_id',payment.id);
        await supabase.from('business_subscriptions').update({ status:'active',last_verified_at:new Date().toISOString(),updated_at:new Date().toISOString() }).eq('profile_id',profileId);
      } else {
        await supabase.from('billing_payment_attempts').upsert({ profile_id:profileId,billing_period:period,amount_minor:amountMinor,currency:'ILS',status:'verified',provider:'morning',provider_attempt_ref:String(providerPaymentId),provider_event_ref:deliveryId||eventId||null },{ onConflict:'provider,provider_attempt_ref' });
      }
    }
  }

  if (topic === 'document/created' && payload.id) {
    const custom = payload.custom;
    const profileId = typeof custom === 'string' ? custom : custom?.profileId;
    if (profileId && /^[-0-9a-f]{36}$/i.test(profileId)) {
      await supabase.from('billing_accounting_documents').upsert({
        profile_id:profileId,provider:'morning',provider_document_ref:String(payload.id),document_number:payload.number?String(payload.number):null,
        document_type:payload.type?String(payload.type):null,amount_minor:Number.isFinite(payload.total)?Math.round(payload.total*100):0,currency:'ILS',
        viewing_url:payload.files?.downloadLinks?.origin||payload.files?.downloadLinks?.he||null,
      },{ onConflict:'provider,provider_document_ref' });
    }
  }

  if (event) await supabase.from('billing_webhook_events').update({ processing_status:'verified',processed_at:new Date().toISOString() }).eq('id',event.id);
  return Response.json({ received:true }, { status:200 });
}
