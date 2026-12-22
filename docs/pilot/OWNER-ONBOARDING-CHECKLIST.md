# Owner Onboarding and Acceptance Checklist

Use the platform-admin interface only after the genuine owner and business details are approved.

## 1. Before invitation

- Confirm this is a Staging participant, not a Production identity.
- Confirm the owner email and one permitted business type.
- Confirm a unique slug using lower-case letters, numbers, and hyphens.
- Confirm pilot write gate remains disabled.
- Confirm no invitation is sent until explicit participant approval.

## 2. Invitation and authentication

- Create or identify the business through the existing `/admin` platform-admin workflow.
- Use `/invite` as the configured Supabase Auth redirect.
- For a new owner, send the existing invitation workflow.
- For an existing invited owner, supply the verified Auth User ID only through the recovery workflow.
- Owner completes Staging login and authentication callback.

## 3. Owner setup

- Confirm `/panel` loads only the owner's own profile and appointments.
- Set display name, public slug, address, city, customer information, and business type.
- For a salon, configure active services with duration and price.
- For a trainer, configure active services and session mode/capacity.
- Configure `weekly_hours` with each day explicitly open or closed.
- Set cancellation notice hours from 0 to 720.
- Review public catalog and available-slot/session output without booking.
- Confirm whether one-time closures or vacation are needed. Date-specific closures and time blocks are not currently supported; use the approved suspension/recurring-hours workaround instead.
- Explain that no email/SMS/WhatsApp notifications are currently sent. The customer must preserve the displayed management/cancellation link.

## 4. Acceptance conditions

- Genuine owner identity confirmed.
- Owner login/logout successful.
- Owner sees no other business data.
- Services or session offerings are complete and valid.
- Weekly schedule is valid and no closed day is expected to appear open.
- Cancellation policy is confirmed.
- Public page preview matches owner information.
- Owner explicitly accepts the Staging setup.
- Separate activation approval is recorded before pilot writes are enabled.

Do not mark a slot approved or active based on database creation alone.

## 5. Failed invitation recovery

- If an invitation fails and no Auth user was created, retry only after the owner email is approved again.
- If an invitation succeeded but business setup failed, use the verified Auth User ID in the admin recovery field and use `השלמת יצירת העסק`; do not send a second invitation.
- If the owner cannot complete login, re-open the valid invite or use the password-reset flow.
