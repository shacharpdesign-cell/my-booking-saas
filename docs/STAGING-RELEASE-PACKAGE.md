# MyBooking Consolidated Staging Release Package

## Package State

- Environment: Staging only
- Hosted project ref: `xcydfltaqgqlfwmhdssd`
- Project identity: **not live-verified by this workspace**
- Deployment state: **not deployable until host identity and restore gates are provided**
- External delivery: remains disabled
- Pilot maintenance: must remain `PILOT_MAINTENANCE_MODE=true` until separately approved
- Hosted database writes: **not performed**

## Migration Order

Apply only after the target's migration history and current schema are inventoried. Do not replay applied migrations.

1. `20261215000000_full_product_foundations.sql`
2. `20261215000001_multi_working_intervals.sql`
3. `20261216000000_beauty_group_fitness_types.sql`
4. `20261218000000_professional_group_fitness.sql`
5. `20261219000000_booking_growth_engine.sql`
6. `20261221000000_smart_growth_actions.sql`
7. `20261222000000_notifications_automation.sql`
8. `20261223000000_wellness_business_type.sql`
9. `20261225000000_whatsapp_cloud_infrastructure.sql`
10. `20261226000000_waitlist_offers_readiness.sql`
11. `20261226010000_notification_operational_status.sql`
12. `20261226020000_waitlist_booking_api_grant.sql`
13. `20261226030000_owner_waitlist_offer_consent.sql`
14. `20261226040000_owner_onboarding_starter_services.sql`
15. `20261227000000_platform_billing_morning.sql`
16. `20261227010000_web_push_pwa.sql`
17. `20261228000000_customer_web_push.sql`
17. `20261228000000_customer_web_push.sql`

## Feature Gates

- Notification operational states: migration 26010000
- Waitlist and offers: migrations 26000000 and 26030000
- Booking API waitlist grant: migration 26020000
- Owner onboarding: migration 26040000
- Wellness: migration 23000000
- Morning billing: migration 27000000, external provider remains disabled
- Web Push: migration 27010000, VAPID and external delivery remain disabled

## Compatibility Validation

Local complete-schema validation is available in the disposable harness. Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .phase2-test/run-tests.ps1
```

This harness is disposable and no-network. It does not contact hosted Staging or Production.

Before applying any migration:

1. Export and compare migration history against this package.
2. Reject duplicate, missing, reordered or unknown versions.
3. Apply each unapplied migration once in a transaction.
4. Verify RLS, triggers and role grants after every migration family.
5. Stop on any catalog mismatch or privilege drift.

## Hosted Go/No-Go Blockers

- Exact Staging project name and ref from the Supabase control plane
- Staging and Production separated
- Current Staging backup/PITR point recorded
- Isolated restore completed by an authorized operator
- Migration history inventory
- Approved staging environment variables
- Approved staging Vercel domain
- Pilot maintenance enabled
- External notification and payment providers disabled

## Staging Read-Only Acceptance

After a separately approved deployment and fixture setup:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File supabase/audits/verify-staging-readonly.ps1 -ConfirmStagingAppOrigin
```

The script requires staging-only variables injected through a secret manager. It never prints secrets or writes application data.

## External Delivery Safety

Do not set any of the following until separately approved:

- `WEB_PUSH_EXTERNAL_DELIVERY_ENABLED=true`
- `META_WHATSAPP_REAL_DELIVERY_ENABLED=true`
- Morning production credentials or live provider mode
- `PILOT_MAINTENANCE_MODE=false`
