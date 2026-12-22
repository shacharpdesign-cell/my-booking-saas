# Staging Auth and Acceptance Package

## Dedicated identities

Create separate synthetic identities rather than borrowing personal or production accounts.

For 1-3 pilot businesses, provision:

- One platform-admin synthetic account.
- One approved owner account per business.
- One public customer identity per test role where Auth is needed.
- One cross-tenant owner account for isolation checks.

Each account must have:

- A unique email.
- Email confirmation completed through a synthetic path.
- A matching `public.profiles.id` only after the profile is authorized.
- No shared password in documentation or source control.

## Owner acceptance

For each business verify:

- Business profile loads only for the owner.
- Business type is one of barber, beauty, wellness or trainer.
- Starter services or approved real services are active.
- Working hours and cancellation policy are correct.
- Public booking catalog matches active services.
- Owner appointment list matches public-created or API-created appointments.
- Cross-owner profile/service/appointment reads return no rows.
- Calendar day/week navigation is usable on mobile.
- Customer profile and booking history are accurate.
- Cancellation and rescheduling retain audit/tenant protection.
- Attendance confirmation changes only the authorized appointment.
- Notifications can be marked read without resolving an underlying event.
- Operational resolution is allowed only through a real business action.

## Platform-admin acceptance

- Non-admin access is denied.
- Approved business activation is audited.
- Suspended businesses remain unavailable to public booking.
- Cross-tenant activation attempts are denied.

## Notification acceptance

- Read and unread are independent from open/resolved status.
- Combined event/read/status/priority/date/search filters work.
- Mark-read does not complete the underlying event.
- Operational resolve is available only where an authorized business action supports it.
- Notification links reach the correct appointment, customer, class or recommendation.
- No duplicate event identity is visible after repeated event creation.

## Pilot gate

Before enabling writes:

- `phase2_private.pilot_control.writes_enabled=false`.
- Approved owner identities and business IDs recorded.
- Migration ledger and pilot gate state verified.
- Staging URL and project reference verified.
- Main production project and credentials excluded.

The gate may be enabled only through separate approval after this checklist passes.
