# Operational Readiness

## Final owner-hours Preview

- Verified Vercel Preview: <https://my-booking-kd6f6s3mh-yair20.vercel.app>
- Demo: <https://my-booking-kd6f6s3mh-yair20.vercel.app/demo>
- Deployment: Preview only; no database migration or Production change
- Status: Ready

## Gate result

The product is ready for controlled first-pilot preparation, with real booking activation remaining separately gated.

## Verified capabilities

### Onboarding

- Platform-admin invitation and recovery workflows are implemented.
- The `/invite` owner password flow is implemented.
- Owner signup/profile retry behavior is locally verified.
- A new platform-admin business is created in suspended status.
- The owner is restricted to its own profile and data.

### Salon

- Owner service add, edit, activate, and deactivate flows are implemented.
- Working hours and split intervals are editable.
- Public availability and appointment management are implemented.
- Owner and customer cancellation paths are implemented.

### Trainer

- Session creation, registration, attendance, capacity, and cancellation flows are implemented and covered by focused local tests.
- Public trainer registration displays the personal cancellation link.

### One-time unavailability

**Classification: P1 / WORKAROUND.**

The product supports recurring weekly intervals and split shifts, but it does not support date-specific closures, vacation ranges, or personal time blocks.

Approved preparation workaround:

- For a full closure, suspend the business through the platform-admin workflow and record the activation window.
- For a short recurring-break need, use split weekly intervals and manually restore the regular schedule.
- Do not rely on ad hoc database edits or claim a date-specific closure is available.

The manual workaround has limitations:

- Existing appointments are not automatically moved or cancelled.
- The owner must communicate closures and changes outside the application.
- The workaround does not send email, SMS, WhatsApp, or owner alerts.
- A full closure requires explicit platform-admin suspension and must be reversed separately.

This is not a pilot blocker while the pilot schedule is small and the admin/owner coordinates the temporary closure manually.

## Notifications

**Classification: PARTIAL / NOT IMPLEMENTED.**

- Booking success is shown in the app.
- A personal management/cancellation link is returned and displayed or copied in the owner/customer journey.
- No email, SMS, WhatsApp, or owner notification provider is implemented.
- Customers must preserve the displayed management link.
- Owners see bookings and cancellations in `/panel`; they do not receive external alerts.

## Operational blockers

No confirmed P0 blocker was found in the scoped readiness checks.

One confirmed compatibility defect was fixed: legacy `start/end` fields now stay synchronized with the first/last working interval while the UI edits split intervals.

## Acceptance procedure

1. Confirm genuine owner identity and approved business type.
2. Send or recover the owner invitation only after approval.
3. Confirm owner login and `/panel` isolation.
4. Configure services or sessions, weekly schedule, cancellation policy, address, and public information.
5. Review the public URL and one customer journey.
6. Confirm owner and customer cancellation behavior.
7. Record separate booking-write activation approval.
8. Keep pilot writes disabled until that approval is granted.

## Recovery procedure

- If an invitation fails but the Auth user exists, supply the verified Auth User ID through the existing admin recovery field.
- If business setup fails after invitation, use the existing retry-completion action; do not send another invitation.
- If the owner cannot log in, use the password reset or re-open the invitation flow.

## Validation evidence

- Platform-admin unit tests: 3/3 passed.
- Weekly-hours owner Playwright cases: 2/2 passed.
- Schedule, Studio Luma, and platform-admin focused unit tests: 14/14 passed.
- Staging pilot writes read-only result: `true|false`.
- Vercel Standard Protection: enabled; bypass entries: 0.
