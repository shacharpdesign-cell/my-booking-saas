# Pilot Status and Business Slots

Allowed statuses: `UNASSIGNED`, `OWNER_PENDING`, `CONFIGURING`, `READY_FOR_REVIEW`, `APPROVED_FOR_ACTIVATION`, `ACTIVE`.

Do not use `ACTIVE` during preparation. No pilot slot becomes `READY_FOR_REVIEW` merely because an Auth or profile record exists.

| Slot | Intended type | Assignment status | Owner | Public slug | Outstanding inputs | Operational status |
|---|---|---|---|---|---|---|
| 1 | Salon | UNASSIGNED | Not supplied | Not supplied | Ready for genuine salon owner handoff: approved owner, name, slug, services, address, schedule, and cancellation policy | ONBOARDING READY — no account or invite sent |
| 2 | Trainer | UNASSIGNED | Not supplied | Not supplied | Ready for genuine trainer owner handoff: approved owner, name, slug, offerings, duration, capacity, schedule, and cancellation policy | ONBOARDING READY — no account or invite sent |
| 3 | Salon or trainer | UNASSIGNED | Not supplied | Not supplied | Business type, genuine owner email, name, slug, offering/session details, schedule, cancellation policy | Optional slot pending approval |

## Status transitions

- `UNASSIGNED -> OWNER_PENDING`: approved owner identity and expected email are supplied; invitation is authorized.
- `OWNER_PENDING -> CONFIGURING`: owner authentication succeeds and an owned business/profile is confirmed.
- `CONFIGURING -> READY_FOR_REVIEW`: service or session setup, valid weekly schedule, cancellation policy, public preview, and owner acceptance are complete.
- `READY_FOR_REVIEW -> APPROVED_FOR_ACTIVATION`: the pilot approver records separate activation approval.
- `APPROVED_FOR_ACTIVATION -> ACTIVE`: only after explicit pilot-write activation approval. This task does not perform the transition.
