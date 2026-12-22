# Legal and Operational Readiness Review

Status: Proposed review artifact only. No legal compliance certification is claimed.

## Current alignment

- Privacy and terms describe owner/customer records, communication, security and third-party providers.
- The implementation includes customer consent, booking cancellation, waitlist offer consent and opt-out structures.
- The public sales demo is browser-only and does not send real messages or store real customer identities.
- Real appointment and owner interfaces use authorized Supabase records.
- Meta delivery is disabled by default.

## Proposed inconsistencies to review

1. Privacy policy should explicitly distinguish real service data from standalone browser-session demo data.
2. Terms should state that Smart Growth recommendations are operational suggestions, not guaranteed outcomes.
3. Terms should state that WhatsApp links or previews do not confirm delivery unless a real provider is activated.
4. Privacy policy should include notification preferences and waitlist consent where implemented.
5. Data retention periods are described generically; add actual approved retention periods before production use.
6. Deletion/export workflows should state which historical appointments, audit records or legal records cannot be removed automatically.
7. Accessibility statement should be checked against actual keyboard/mobile behavior and separately dated.
8. Consent copy should distinguish booking consent from optional availability-offer consent.

## Before production

- Review by qualified Israeli counsel or product-owner authorized reviewer.
- Confirm customer contact, marketing, consent and opt-out wording.
- Confirm processor/subprocessor and cross-border hosting disclosures.
- Confirm retention and deletion timelines.
- Confirm cancellation and rescheduling policy language.
- Confirm accessibility claim language matches tested scope.
