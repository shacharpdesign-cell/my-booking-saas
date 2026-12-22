# Pilot Activation and Rollback Runbook

Preparation only. Do not execute activation until separate operator approval names the Staging project, approved businesses, activation operator, and change window.

## Activation scope

The current database gate is global, not business-specific:

- `phase2_private.pilot_control.singleton=true`
- `phase2_private.pilot_control.writes_enabled=false`
- All pilot write gates apply to profiles, services, appointments, customers, trainer series/sessions/registrations.

Enabling the row exposes writes for every configured Staging business. Pilot preparation must ensure no unapproved or incomplete business is published or activated before opening the gate.

## Pre-activation checklist

- Staging project exactly: `xcydfltaqgqlfwmhdssd`
- Application URL exactly: `https://my-booking-conafvp8x-yair20.vercel.app`
- 1-3 business owners and configurations explicitly approved.
- Each approved business is active and complete.
- Weekly schedule and cancellation policy accepted.
- Public page preview completed.
- `PILOT_MAINTENANCE_MODE=false` is appropriate for approved activation.
- `BOOKING_DATABASE_URL` uses `booking_api` and Staging pooler/direct endpoint over TLS.
- Production project remains `pgcfqexwnzbonydtyiey` and is untouched.
- Separate recovery window and rollback owner are assigned.

## Activation sequence

Execute only after approval:

1. Read the current pilot-control state.
2. Verify `writes_enabled=false` before any change.
3. Verify approved businesses are complete and suspended/active state matches readiness.
4. Enable writes through the trusted operator connection:

```sql
UPDATE phase2_private.pilot_control
SET writes_enabled = true, updated_at = clock_timestamp()
WHERE singleton = true;
```

5. Verify `writes_enabled=true` with a read-only query.
6. Verify public and owner smoke checks for one approved salon and one approved trainer if applicable.
7. Record the operator, timestamp, approved business IDs, and rollback window.

Do not enable pilot writes as part of this preparation task.

## First permitted booking verification

- Use only a disposable customer and approved Staging business.
- Verify availability, one successful booking, overlap rejection, owner visibility, and cancellation according to the approved policy.
- Verify no Production data or credentials are involved.

## Rollback

If an issue occurs:

1. Set `writes_enabled=false` immediately:

```sql
UPDATE phase2_private.pilot_control
SET writes_enabled = false, updated_at = clock_timestamp()
WHERE singleton = true;
```

2. Set `PILOT_MAINTENANCE_MODE=true` in the Staging deployment if traffic must stop immediately.
3. Preserve existing appointments, cancellations, customers, registrations, and audit history.
4. Do not truncate or delete business/customer records as a routine rollback.
5. Suspend affected businesses if necessary using the platform-admin workflow.
6. Record the trigger, timestamp, impact, and recovery decision.

## Verification after rollback

- Database pilot gate is `false`.
- Staging maintenance state matches the intended closed state.
- Existing records remain readable and unchanged unless a legitimate user or owner action occurred.
- Production remains untouched.
