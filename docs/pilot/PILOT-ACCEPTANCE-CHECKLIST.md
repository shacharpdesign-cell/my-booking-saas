# Pilot Acceptance Checklist

Use one checklist per business slot. Complete it before any activation approval.

## Identity and isolation

- [ ] Genuine owner identity is confirmed and approved.
- [ ] Staging owner account/login is complete.
- [ ] Owner can access only its own profile, services, appointments, and settings.
- [ ] Owner cannot view another pilot business or platform-admin data.
- [ ] Business owner is not granted platform-admin privileges.

## Business configuration

- [ ] Display name is genuine and approved.
- [ ] Public slug is unique and valid.
- [ ] Business type is correct: salon or trainer.
- [ ] Address, city, and customer information are approved for public display.
- [ ] Services or trainer offerings are complete, active, and priced.
- [ ] Durations and booking intervals are valid.
- [ ] Weekly schedule is valid and closed days are correct.
- [ ] Cancellation policy is confirmed.
- [ ] Trainer capacity/session mode is confirmed, if applicable.

## Public preview

- [ ] Public catalog shows only the approved business fields.
- [ ] Public availability or session listing is correct.
- [ ] Public booking UI remains unable to persist an appointment or registration.
- [ ] Any temporary maintenance/error state is understandable and not misleading.
- [ ] No internal role, credential, SQL, or customer identifier is exposed.

## Approval

- [ ] Owner reviewed the public page and settings.
- [ ] Owner accepted the proposed pilot setup.
- [ ] Pilot administrator/approver recorded `APPROVED_FOR_ACTIVATION` separately.
- [ ] Pilot writes remain disabled until a separate activation approval is issued.
- [ ] Business status is ready for the global gate scope: activation would expose all configured Staging businesses, not only this slot.

## Activation evidence

- [ ] Approved business IDs recorded outside Git and protected by approved operators.
- [ ] `phase2_private.pilot_control.writes_enabled=false` immediately before activation approval.
- [ ] Rollback operator and change window assigned.
- [ ] Pilot write activation is not performed during preparation.
