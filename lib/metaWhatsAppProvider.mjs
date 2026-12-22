export const META_GRAPH_DEFAULT = 'https://graph.facebook.com';

export function classifyMetaError(status, payload = {}) {
  const code = Number(payload?.error?.code || status || 0);
  const subcode = Number(payload?.error?.error_subcode || 0);
  if (status === 429 || code === 429) return { kind:'rate_limit', retryable:true };
  if (status >= 500 || code >= 500) return { kind:'server_error', retryable:true };
  if ([4, 10, 17, 190, 200, 263].includes(code)) return { kind:'auth_or_permission', retryable:false };
  if ([100, 132, 133, 135].includes(code)) return { kind:'invalid_request_or_recipient', retryable:false };
  if ([131026, 131047, 131051].includes(code) || [131026, 131047, 131051].includes(subcode)) return { kind:'template_or_recipient', retryable:false };
  return { kind:'unknown', retryable:status === 408 || status === 0 };
}

export function validateTemplateDelivery({ realDeliveryEnabled, graphApiVersion, phoneNumberId, accessToken, recipientPhone, templateName, languageCode }) {
  if (!realDeliveryEnabled) return { ok:false, code:'REAL_DELIVERY_DISABLED' };
  if (!/^v\d+(?:\.\d+)?$/.test(String(graphApiVersion || '').trim())) return { ok:false, code:'INVALID_GRAPH_VERSION' };
  if (!/^\d{5,30}$/.test(String(phoneNumberId || '').trim())) return { ok:false, code:'INVALID_PHONE_NUMBER_ID' };
  if (!/^\+?[1-9]\d{7,14}$/.test(String(recipientPhone || '').trim())) return { ok:false, code:'INVALID_RECIPIENT' };
  if (!String(templateName || '').trim() || !/^[a-z][a-z0-9_]{0,512}$/i.test(templateName)) return { ok:false, code:'INVALID_TEMPLATE' };
  if (!String(languageCode || '').trim() || !/^[a-z]{2}(?:_[A-Z]{2})?$/.test(languageCode)) return { ok:false, code:'INVALID_LANGUAGE' };
  if (!String(accessToken || '').trim()) return { ok:false, code:'MISSING_ACCESS_TOKEN' };
  return { ok:true };
}

export class MetaWhatsAppCloudAdapter {
  constructor({ realDeliveryEnabled=false, graphApiVersion='', baseUrl=META_GRAPH_DEFAULT, fetchImpl=globalThis.fetch, timeoutMs=10000 } = {}) {
    this.realDeliveryEnabled=realDeliveryEnabled;
    this.graphApiVersion=String(graphApiVersion || '').trim();
    this.baseUrl=String(baseUrl || META_GRAPH_DEFAULT).replace(/\/$/, '');
    this.fetchImpl=fetchImpl;
    this.timeoutMs=Math.min(Math.max(Number(timeoutMs)||10000,1000),30000);
  }

  async sendTemplate({ phoneNumberId, accessToken, recipientPhone, templateName, languageCode='he', components=[] } = {}) {
    const validation=validateTemplateDelivery({ realDeliveryEnabled:this.realDeliveryEnabled, graphApiVersion:this.graphApiVersion, phoneNumberId, accessToken, recipientPhone, templateName, languageCode });
    if (!validation.ok) return { ok:false, state:'skipped', errorCode:validation.code, retryable:false };

    const controller=new AbortController();
    const timer=setTimeout(()=>controller.abort(),this.timeoutMs);
    try {
      const response=await this.fetchImpl(`${this.baseUrl}/${encodeURIComponent(this.graphApiVersion)}/${encodeURIComponent(phoneNumberId)}/messages`, {
        method:'POST',
        headers:{ Authorization:`Bearer ${accessToken}`, 'Content-Type':'application/json' },
        body:JSON.stringify({ messaging_product:'whatsapp', recipient_type:'individual', to:String(recipientPhone).replace(/^\+/, ''), type:'template', template:{ name:templateName, language:{ code:languageCode }, ...(components.length?{ components }: {}) } }),
        signal:controller.signal,
      });
      let payload={};
      try { payload=await response.json(); } catch { payload={}; }
      if (!response.ok) {
        const classification=classifyMetaError(response.status,payload);
        return { ok:false, state:'failed', errorCode:`META_${classification.kind.toUpperCase()}`, retryable:classification.retryable, status:response.status, payload };
      }
      const messageId=payload?.messages?.[0]?.id;
      if (!messageId) return { ok:false, state:'uncertain', errorCode:'META_RESPONSE_MISSING_MESSAGE_ID', retryable:true };
      return { ok:true, state:'submitted', providerMessageId:messageId, payload };
    } catch (error) {
      if (error?.name==='AbortError') return { ok:false, state:'uncertain', errorCode:'META_TIMEOUT', retryable:true };
      return { ok:false, state:'uncertain', errorCode:'META_NETWORK_ERROR', retryable:true };
    } finally {
      clearTimeout(timer);
    }
  }
}
