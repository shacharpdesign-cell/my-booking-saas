# MyBooking Launch Environment and Release Matrix

## Environment boundaries

| Environment | Purpose | Data | External delivery | Writes |
|---|---|---|---|---|
| Local development | Implement and inspect UI/API | Public Supabase project or disposable local data only | Disabled | Explicit local configuration |
| Disposable harness | SQL/RLS/Auth/API/Playwright verification | Synthetic identities and businesses | Disabled | Controlled inside rollback containers |
| Staging | Separate authenticated acceptance | Dedicated synthetic or approved owners | Disabled until activation approval | Pilot gate explicitly false until approved |
| Production | Customer and owner service | Real authorized records only | Disabled until activation approval | Separate production gate |
| Public sales demo | Anonymous sales demonstration | Browser session synthetic data only | WhatsApp link opens manually; no send | Browser-only |

## Development configuration

Required public browser variables:

- `NEXT_PUBLIC_SUPABASE_URL`
- `NEXT_PUBLIC_SUPABASE_ANON_KEY`

Never expose in browser code:

- `BOOKING_DATABASE_URL`
- Supabase service-role key
- Meta app secret or access tokens
- WhatsApp webhook credentials
- Notification scheduler secret

Installation:

```powershell
npm install
npm run dev
```

Standalone demo:

```powershell
cd sales-demo
npm install
npm run dev
```

## Lead delivery

The standalone public form does not claim delivery when no mechanism is configured.

Optional server-only variables:

- `SALES_LEAD_ENDPOINT`
- `SALES_LEAD_AUTH_TOKEN`

The route validates consent, honeypot, elapsed submission time and payload limits, then posts server-side only to the configured authorized endpoint.

## Staging inventory

- Project: `xcydfltaqgqlfwmhdssd`, PostgreSQL 17.11.
- Dedicated synthetic Auth identities are required for owner/customer acceptance.
- Pilot control must remain `writes_enabled=false` until separate approval.
- Migration sequence must follow repository migration history and never replay applied versions.
- Baseline is not production-migration baselined; do not replay or use `supabase db push` blindly.

Staging preflight:

1. Confirm project reference and TLS configuration.
2. Confirm migration ledger and pending versions.
3. Confirm no hosted write gate is already enabled.
4. Confirm dedicated Auth users exist and have matching profile IDs.
5. Confirm RLS cross-tenant reads are rejected.
6. Confirm service, appointment and trainer routes return authorized data only.

Postflight:

1. Run read-only API smoke checks.
2. Verify public catalog and anonymous availability.
3. Verify owner login and profile binding.
4. Verify notification read/mark-all behavior.
5. Verify calendar and dashboard ranges.
6. Record migration hashes and changed objects.

Rollback:

- For application deployment: redeploy the previous READY deployment.
- For migration: use the migration-specific reviewed rollback only; do not use destructive data operations as routine rollback.
- For pilot writes: set `phase2_private.pilot_control.writes_enabled=false` immediately.
- For Meta delivery: set real delivery disabled and preserve audit records.

## Production package

Before release, inventory:

- Public and anon Supabase variables.
- Server-only database URL and credentials.
- Notification scheduler secret.
- Meta credentials and template status, even though disabled.
- Vercel project and alias references.
- DNS and custom-domain configuration.
- Backup schedule and restore owner.
- Log and error-alert destinations.
- Rate limits and abuse-monitoring thresholds.

Release gates:

- Auth and RLS tenant isolation passed.
- Migration preflight/postflight completed.
- Pilot and feature gates remain closed until approval.
- Public sales alias remains separate from the main application.
- Privacy, terms and accessibility copy reviewed.
- Backup and rollback dry run completed.

## Observability

Record at minimum:

- HTTP 4xx/5xx trends.
- Booking conflict and overlap errors.
- Supabase Auth failures.
- Notification RPC failures.
- Scheduler claim and retry state.
- Pilot gate state.
- Public sales anonymous availability failures.

No credential value or customer phone number should appear in logs.
