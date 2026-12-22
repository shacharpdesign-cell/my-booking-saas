# MyBooking Morning Billing Release Candidate

## Status

Local and sandbox-only release candidate. Provider is disabled by default. No hosted database migration, production deployment, real charge, real accounting document or public sales-demo redeployment was performed.

## Current local validation

- Billing unit tests: 11 passed, 0 failed.
- Platform-admin unit tests: 3 passed, 0 failed.
- Roadmap foundation tests: 8 passed, 0 failed.
- Standalone Playwright suite: 12 passed, 0 failed.
- API validation Playwright suite: 2 passed, 0 failed.
- ESLint: passed, zero warnings in the final run.
- TypeScript: passed with no diagnostics.
- Production build: passed, 37 routes/pages generated.
- Existing Morning sandbox credentials: unavailable; live sandbox acceptance remains pending.
- Billing route with invalid bearer token: 401.
- Forged webhook unit and HMAC tests: passed.
- Canonical local webhook route: resolved. `/api/morning-webhook` is registered and POST returns 503 with `Webhook verification is not configured` until sandbox credentials and a webhook secret are configured.
- Billing admin route: `/api/admin/businesses?action=billing` and health route return 401 for invalid bearer tokens.
- Local `/admin` desktop/mobile asset loading: verified clean. CSS and JavaScript chunks returned HTTP 200 with correct MIME types.
- Chromium console/page errors: none at 1440×900 and 390×844.

Screenshots: `billing-evidence/super-admin-desktop.png` and `billing-evidence/super-admin-mobile.png`.

## Official contract references

- API overview: https://www.greeninvoice.co.il/help-center/api/
- API key creation: https://www.greeninvoice.co.il/help-center/generating-api-key/
- Developer API: https://developers.morning.co/api
- Authentication: OAuth 2.0 `client_credentials`; one-hour access token; bearer token.
- Sandbox API: `https://sandbox.d.greeninvoice.co.il/api/v1`
- Production API: `https://api.greeninvoice.co.il/api/v1`
- Webhooks: https://www.greeninvoice.co.il/help-center/creating-webhook/
- Webhook verification: HMAC-SHA256 over raw request bytes with `x-webhook-signature`.
- Available webhook topics include `document/created`, `client/created`, `payment/received`, and other account events.
- Recurring link: https://www.greeninvoice.co.il/help-center/recurring-charges-link/
- Saved-client recurring charge: https://www.greeninvoice.co.il/help-center/create-client-recurring-charges/

## Verified capabilities

- OAuth 2.0 authentication and 1-hour token expiration handling.
- Sandbox and production base URL separation.
- HMAC-SHA256 webhook signatures on raw bytes.
- `payment/received` and `document/created` webhook topics.
- Customer, document and payment resources are documented in Morning developer API resources.
- API and webhook access require a Best-or-higher plan and a payment-processor add-on for recurring authorization where applicable.
- Recurring authorization/charges for a saved client are also dashboard/business-configuration workflows; API release is bounded by the official contract and commercial setup.

## Implemented boundary

- Provider-neutral subscription and payment domain.
- Integer minor ILS units in payment and subscription models.
- Independent subscription, payment and reconciliation statuses.
- Morning server-only adapter with token cache, 1-hour expiration refresh, timeout and bounded retry.
- Disabled-by-default environment configuration.
- Raw HMAC webhook verification and duplicate delivery recording.
- Provider document association and viewing-link storage when Morning sends an authorized `document/created` event.
- Owner-only subscription/payment/document access through Supabase RLS.
- Super Admin billing overview and manual correction RPC boundary.
- Auditable manual corrections with note and actor.
- Browser payment return is never used as payment success evidence.

## Pending integration boundary

- Live sandbox credentials are required for actual connectivity.
- Live sandbox document creation is pending credentials and sandbox account setup.
- Live recurring authorization is pending API support verification, Best plan, processor add-on and any commercial agreement.
- Direct provider payment initiation is not activated until a documented payment endpoint and exact request contract are verified in the sandbox.
- Production provider calls remain blocked by code policy even if credentials are set.

## Required sandbox variables

```text
MORNING_ENABLED=0
MORNING_ENVIRONMENT=sandbox
MORNING_API_BASE_URL=https://sandbox.d.greeninvoice.co.il/api/v1
MORNING_IDP_BASE_URL=https://sandbox.d.greeninvoice.co.il
MORNING_CLIENT_ID=
MORNING_CLIENT_SECRET=
MORNING_WEBHOOK_SECRET=
MORNING_HTTP_TIMEOUT_MS=10000
```

Set `MORNING_ENABLED=1` only after a sandbox account and API key exist.

## Sandbox setup

1. Create or sign in to the Morning sandbox account.
2. Configure a fictitious sandbox business.
3. Purchase or activate the sandbox Best test subscription required for API access.
4. Create the sandbox API key. Store only the client ID and secret in the server environment.
5. Configure a webhook secret and subscribe to `payment/received` and `document/created` in the Morning developer tools.
6. Set the environment variables locally.
7. Restart the Next.js server and use the private integration-health route through an authorized Super Admin session.
8. Test mock document/payment operations before any production credentials exist.

## Migration inventory

- `supabase/migrations/20261227000000_platform_billing_morning.sql`

The migration is additive and is a release-candidate artifact. It was not executed against a hosted or local database.

## Security boundaries

- Provider secrets are server-only.
- Card numbers and CVV values are never collected or stored.
- Platform subscription revenue is separate from independent business customer revenue.
- Independent business payment routing is not activated.
- Grow remains a separate future integration.
