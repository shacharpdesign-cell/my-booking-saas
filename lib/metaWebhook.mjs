import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

export function verifyMetaWebhookSignature({ rawBody, signatureHeader, appSecret }) {
  if (!rawBody || !signatureHeader || !appSecret) return false;
  const match=/^sha256=([0-9a-f]{64})$/i.exec(String(signatureHeader).trim());
  if (!match) return false;
  const received=Buffer.from(match[1].toLowerCase(), 'hex');
  const expected=Buffer.from(createHmac('sha256', appSecret).update(rawBody).digest('hex'), 'hex');
  return received.length===expected.length && timingSafeEqual(received, expected);
}

export function normalizeMetaWebhookEvent(payload) {
  const result=[];
  for (const entry of payload?.entry || []) {
    for (const change of entry?.changes || []) {
      const value=change?.value || {};
      const wabaId=entry?.id || value?.metadata?.phone_number_id ? String(entry?.id || '') : '';
      const phoneNumberId=String(value?.metadata?.phone_number_id || '');
      for (const status of value?.statuses || []) {
        const statusName=String(status?.status || '').toLowerCase();
        const providerMessageId=String(status?.id || '');
        const timestamp=String(status?.timestamp || '');
        if (!providerMessageId || !['sent','delivered','read','failed','pending','deleted'].includes(statusName)) continue;
        result.push({
          deduplicationKey:createHash('sha256').update(`status:${providerMessageId}:${statusName}:${timestamp}`).digest('hex'),
          wabaId,
          phoneNumberId,
          providerMessageId,
          eventType:'messages_status',
          status:statusName,
        });
      }
    }
  }
  return result;
}
