# Meta WhatsApp Cloud API Activation

Status: IMPLEMENTED LOCALLY — EXTERNAL ACTIVATION NOT APPROVED — NO META ACCOUNT OR API CALLS

## Implemented locally

- Provider-neutral notification jobs and simulated WhatsApp delivery remain in use.
- Server-side Meta WhatsApp Cloud adapter with configurable Graph API version and timeout.
- Server-only credential references. Access tokens are never stored in database rows or browser payloads.
- Multi-tenant WhatsApp connection tables and connection audit records.
- Embedded Signup callback and replay-state infrastructure.
- Owner WhatsApp connection state and template catalog UI.
- Signed webhook verification with raw-body HMAC SHA-256 and constant-time comparison.
- Webhook event deduplication and tenant resolution.
- Delivery status reconciliation for sent, delivered, read and failed events.
- Smart Growth approval endpoint with consent, stale-offer and opt-out checks.
- Bounded retries, simulated-only default and pilot-write safeguards.

## External prerequisites

1. Create or verify a Meta Business Portfolio.
2. Complete applicable business verification.
3. Create a Meta business type app or app with an eligible use case.
4. Enable Facebook Login for Business and create a WhatsApp Embedded Signup configuration.
5. Obtain Advanced Access and App Review approval for required WhatsApp and business permissions.
6. If MyBooking serves multiple businesses, satisfy applicable Tech Provider access and approval requirements.
7. Register the WhatsApp Business Account and phone number.
8. Configure the webhook product and subscribe to messages/status events.
9. Submit and obtain Meta approval for Hebrew utility and, separately, approved marketing templates.
10. Configure server-only credentials and secrets.
11. Verify billing responsibility and current Meta pricing independently at activation time.

## Required environment configuration

No credentials are included in this repository. Configure these only outside the browser:

- `META_GRAPH_API_VERSION`
- `META_APP_ID`
- `META_APP_SECRET`
- `META_WHATSAPP_CONFIG_ID`
- `META_WHATSAPP_WEBHOOK_VERIFY_TOKEN`
- `META_WHATSAPP_REAL_DELIVERY_ENABLED=true` only after separate activation approval
- `META_HTTP_TIMEOUT_MS`
- One server-only credential reference per business, resolved by the server at runtime

Use HTTPS callback and webhook URLs. Store no access token in `whatsapp_connections` or API responses.

## Embedded Signup sequence

1. Owner opens MyBooking owner settings and chooses official connection setup.
2. Server creates a random hashed state/nonce session with a short expiration.
3. Browser invokes the configured Meta Embedded Signup experience only after external activation.
4. Meta redirects back with a one-use authorization code and state.
5. Server verifies state replay protection and tenant binding.
6. Server exchanges the code using server-only credentials.
7. Server retrieves and verifies WABA ID, phone number ID and display phone number.
8. Server stores only identifiers and a credential reference; it never stores or returns the access token.
9. Connection status becomes connected only after server verification succeeds.

## Webhook sequence

1. Meta calls the public HTTPS webhook endpoint.
2. The endpoint verifies the `hub.mode`, `hub.verify_token` and challenge for GET verification.
3. POST requests verify `X-Hub-Signature-256` against the raw body and app secret using constant-time HMAC SHA-256.
4. Payload WABA and phone-number IDs resolve exactly one MyBooking tenant.
5. `statuses.id` correlates provider submission to the notification job.
6. `sent`, `delivered`, `read` and `failed` statuses update only through monotonic reconciliation.
7. Duplicate payloads use a deterministic deduplication key and are ignored.

## Template activation

No template is approved by this repository. Draft names and categories are only preparation artifacts. Submit each template through Meta, verify language and parameters, and store the approved provider template ID and status only after confirmation.

## Controlled real-message acceptance

Before pilot activation:

- Use an approved test phone number and template.
- Keep the pilot write gate disabled until separate activation approval.
- Send one test message to an explicitly authorized recipient.
- Verify submitted, delivered and, when available, read status reconciliation.
- Test timeout, rate-limit and failed-status behavior.
- Verify no duplicate webhook event or duplicate send is created.
- Keep an audit and cleanup record.
- Restore real delivery disablement and remove test credentials when testing ends.

## Current limitations

- No Meta account or application exists as part of this implementation.
- No WABA or phone number is connected.
- No real template is approved or submitted.
- No external message is sent in tests or local development.
- Pricing and billing responsibility must be verified directly at activation time.
