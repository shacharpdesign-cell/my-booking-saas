import crypto from 'node:crypto';

export function verifyMorningWebhookSignature(rawBody, signature, secret) {
  if (!secret || !signature || !Buffer.isBuffer(rawBody) && typeof rawBody !== 'string') return false;
  const expected = crypto.createHmac('sha256', secret).update(rawBody).digest('hex');
  const supplied = Buffer.from(signature, 'utf8');
  const computed = Buffer.from(expected, 'utf8');
  return supplied.length === computed.length
    && crypto.timingSafeEqual(supplied, computed);
}

export function getMorningEnvironmentConfig(env = process.env) {
  const sandbox = env.MORNING_ENVIRONMENT === 'sandbox';
  const enabled = env.MORNING_ENABLED === '1';
  const apiBaseUrl = env.MORNING_API_BASE_URL
    || (sandbox ? 'https://sandbox.d.greeninvoice.co.il/api/v1' : 'https://api.greeninvoice.co.il/api/v1');
  const idpBaseUrl = env.MORNING_IDP_BASE_URL
    || (sandbox ? 'https://sandbox.d.greeninvoice.co.il' : 'https://api.greeninvoice.co.il');
  return {
    enabled,
    sandbox,
    apiBaseUrl: apiBaseUrl.replace(/\/$/, ''),
    idpBaseUrl: idpBaseUrl.replace(/\/$/, ''),
    clientId: env.MORNING_CLIENT_ID || '',
    webhookSecret: env.MORNING_WEBHOOK_SECRET || '',
    timeoutMs: Number.parseInt(env.MORNING_HTTP_TIMEOUT_MS || '10000', 10),
  };
}

export class MorningProviderAdapter {
  constructor(config = getMorningEnvironmentConfig(), fetchImpl = globalThis.fetch) {
    this.config = config;
    this.fetchImpl = fetchImpl;
    this.cachedToken = null;
  }

  isConfigured() {
    return this.config.enabled && Boolean(this.config.clientId && process.env.MORNING_CLIENT_SECRET);
  }

  isSandboxOnly() {
    return this.config.sandbox;
  }

  async getAccessToken() {
    if (!this.isConfigured()) throw new Error('Morning integration is disabled or not configured');
    const nowSeconds = Math.floor(Date.now() / 1000);
    if (this.cachedToken?.accessToken && this.cachedToken.expiresAt - 60 > nowSeconds) {
      return this.cachedToken.accessToken;
    }

    const body = {
      grant_type: 'client_credentials',
      client_id: this.config.clientId,
      client_secret: process.env.MORNING_CLIENT_SECRET,
    };
    const response = await this.request(`${this.config.idpBaseUrl}/idp/v1/oauth/token`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
    const payload = await response.json();
    if (!response.ok || !payload.accessToken) throw new Error('Morning authentication failed');
    this.cachedToken = {
      accessToken: payload.accessToken,
      expiresAt: Number(payload.expiresAt) || nowSeconds + 3600,
    };
    return payload.accessToken;
  }

  async request(url, options = {}) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.config.timeoutMs);
    try {
      let attempts = 0;
      while (attempts < 2) {
        attempts += 1;
        try {
          return await this.fetchImpl(url, { ...options, signal: controller.signal });
        } catch (error) {
          if (attempts >= 2 || controller.signal.aborted) throw error;
          await new Promise((resolve) => setTimeout(resolve, 150 * attempts));
        }
      }
      throw new Error('Morning request failed');
    } finally {
      clearTimeout(timeout);
    }
  }

  async authenticatedGet(path) {
    const token = await this.getAccessToken();
    const response = await this.request(`${this.config.apiBaseUrl}${path}`, {
      method: 'GET',
      headers: { authorization: `Bearer ${token}`, accept: 'application/json' },
    });
    if (!response.ok) throw new Error(`Morning API GET failed (${response.status})`);
    return response.json();
  }

  async createClient(client) {
    if (!this.config.sandbox) throw new Error('Client creation is restricted to sandbox until production activation');
    const token = await this.getAccessToken();
    const response = await this.request(`${this.config.apiBaseUrl}/clients`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify(client),
    });
    if (!response.ok) throw new Error(`Morning client creation failed (${response.status})`);
    return response.json();
  }

  async createDocument(document) {
    if (!this.config.sandbox) throw new Error('Document creation is restricted to sandbox until production activation');
    const token = await this.getAccessToken();
    const response = await this.request(`${this.config.apiBaseUrl}/documents`, {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify(document),
    });
    if (!response.ok) throw new Error(`Morning document creation failed (${response.status})`);
    return response.json();
  }

  async verifySandboxConnectivity() {
    if (!this.isConfigured()) {
      return { configured:false, connected:false, sandbox:this.config.sandbox, disabled:!this.config.enabled };
    }
    if (!this.config.sandbox) {
      return { configured:true, connected:false, sandbox:false, disabled:false, reason:'Production provider calls are disabled by release policy' };
    }
    await this.getAccessToken();
    return { configured:true, connected:true, sandbox:true, disabled:false };
  }
}
