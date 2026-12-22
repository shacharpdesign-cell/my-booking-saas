# First 1-3 Business Pilot Preparation

Staging-only preparation package for the first controlled pilot.

- Staging project: `xcydfltaqgqlfwmhdssd`
- Staging application: `https://my-booking-conafvp8x-yair20.vercel.app`
- Production project: `pgcfqexwnzbonydtyiey` (out of scope)
- Current booking state: disabled by `phase2_private.pilot_control.writes_enabled=false`

This package prepares onboarding and acceptance. It does not create customers, appointments, trainer registrations, invitations, or pilot businesses.

## Package

- [Pilot status and business slots](./PILOT-STATUS.md)
- [Owner onboarding checklist](./OWNER-ONBOARDING-CHECKLIST.md)
- [Pilot acceptance checklist](./PILOT-ACCEPTANCE-CHECKLIST.md)
- [Business configuration template](./BUSINESS-CONFIGURATION-TEMPLATE.md)
- [Activation and rollback runbook](./ACTIVATION-ROLLBACK-RUNBOOK.md)
- [Studio Luma demo entry](./STUDIO-LUMA-DEMO.md)

## Current readiness

- Three slots are prepared and all are `UNASSIGNED`.
- Slot 1 is reserved for a salon; Slot 2 for a trainer; Slot 3 is optional.
- No real participant details, names, phone numbers, emails, or owner accounts are fabricated.
- Database migrations 1-6 are deployed.
- Salon, trainer, owner, admin, and concurrency evidence is complete.
- Pilot writes are currently disabled.
- Production has not been changed.
- Business slots are unassigned until genuine participant details and approval are supplied.
