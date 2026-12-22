# Pre-Pilot Acceptance Package

Status: PREPARED — NOT APPROVED — HOSTED/STAGING UNCHANGED

## Deployment scope

Apply no migration and enable no pilot writes until separate approval. This package covers only Hosted Staging preparation.

## Pending forward migration sequence

After live project identity and logical backup approval:

1. `20261215000000_full_product_foundations.sql`
2. `20261215000001_multi_working_intervals.sql`
3. `20261216000000_beauty_group_fitness_types.sql`
4. `20261218000000_professional_group_fitness.sql`
5. `20261219000000_booking_growth_engine.sql`
6. `20261221000000_smart_growth_actions.sql`
7. `20261222000000_notifications_automation.sql`

Do not replay migrations already present. Because migration history is not baselined, compare schema objects and migration content before execution.

## Preflight

- Verify project ref and control-plane project identity.
- Confirm `phase2_private.pilot_control.writes_enabled=false`.
- Confirm `booking_executor` and `booking_api` least-privilege roles exist.
- Confirm the existing trainer tables, pilot functions and write gates remain intact.
- Capture and hash schema/data/role dumps before changes.
- Confirm no pending production-like domain or credential configuration is present.

## Authorized synthetic identities

Provision dedicated synthetic Auth identities only for:

- One platform administrator.
- One Barber owner.
- One Beauty owner.
- One group-fitness owner.
- One public customer per industry workflow.

No synthetic profile may substitute for a real Auth user. Cleanup all synthetic users, profiles and rows after acceptance unless the approved staging dataset requires retention.

## Acceptance scenarios

### Platform administrator

- Anonymous admin API denial.
- Owner admin API denial.
- Authorized business listing.
- Invitation and suspended-business creation.
- Activation and audit behavior.
- Cross-tenant denial.

### Barber owner

- Login, profile and own-appointment isolation.
- Service create/edit/activate/deactivate.
- Weekly hours and booking policy.
- Public booking, owner transition, cancellation and rescheduling.
- Owner attendance status and notification center.

### Beauty owner

- Login and profile isolation.
- Treatment create/edit/activate/deactivate.
- Public booking, cancellation and rescheduling.
- Attendance confirmation and owner notification status.

### Group-fitness owner

- Class creation and per-occurrence capacity override.
- Recurring and independent occurrences.
- Manual participant registration and cancellation.
- Concurrent registration rejection and fully-booked behavior.
- Restored capacity after cancellation.
- Owner notification and Smart Growth availability opportunity.

### Public customer

- Public booking/registration from the correct industry route.
- Secure management link lookup, reschedule and cancel.
- Attendance confirmation with valid, expired and invalid tokens.
- Repeated confirmation remains idempotent.
- Reschedule/cancellation invalidates stale confirmation and reminders.

## Scheduler and notification acceptance

- Keep notification provider in `disabled` or `simulated` mode.
- Configure `NOTIFICATION_SCHEDULER_SECRET` only server-side.
- Exercise one claimed job, one simulated success and one bounded retry locally.
- Verify simulated delivery is never presented as genuine dispatch.
- Verify no real Meta, SMS or email provider is activated.
- Keep pilot writes false until separate activation approval.

## Postflight

- Recheck migration ledger and schema objects.
- Verify RLS policies and least-privilege grants.
- Verify pilot write gate remains disabled.
- Verify no notification job contains real external provider credentials.
- Verify no synthetic contact data remains except explicitly approved fixtures.
- Capture pass/fail evidence and screenshots.

## Rollback and recovery

- Stop on any SQL error or unexpected ACL/RLS/dependency mismatch.
- Do not repair migration history or replay partial committed migrations.
- Restore only from the approved logical backup through separate approval.
- Restore the pilot gate to `false` immediately after acceptance testing.
- Remove temporary synthetic identities and rows.

## Existing Vercel cleanup

- Remove the previously reported Vercel automation-bypass entry only through the authenticated Vercel dashboard.
- Do not recreate bypasses or weaken SSO/password protection.

## Security boundaries

- No production database mutation.
- No pilot-write activation.
- No public sales demo redeployment.
- No external provider activation.
- No payments, invoicing or SMS.
