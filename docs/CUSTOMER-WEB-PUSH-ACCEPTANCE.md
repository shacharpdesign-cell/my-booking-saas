# Customer Web Push Acceptance

## Activation

Customer notification activation is optional and occurs only after a successful booking or in the secure customer management page.

- Booking completion never depends on notification permission.
- Permission is requested only after an explicit button press.
- Refused or blocked permission remains usable through the management link and calendar event.
- External delivery remains disabled until approved by the pilot operator.

## Android / Chrome

1. Open a real Staging booking on Android Chrome.
2. Complete a booking and choose `הפעלת התראות לתור`.
3. Approve the browser notification permission prompt.
4. Confirm the browser/device appears in the authorized booking-management subscription.
5. Repeat on a second Android device or Chrome profile.
6. Confirm confirmation, reminder, cancellation, reschedule and attendance events reach only the matching booking device(s).
7. In Chrome settings, block notifications and confirm the UI offers the secure management link and calendar alternative.

## iPhone / iOS Safari

1. Open Staging in Safari on iOS 16.4 or later.
2. Complete a booking.
3. Use Safari Share, then `Add to Home Screen`.
4. Open MyBooking from the Home Screen icon.
5. Choose `הפעלת התראות לתור` and approve iOS notification permission.
6. Confirm receipt while open, in the background and after the app is closed.
7. Tap the notification and open `/manage` or the existing secure management link.
8. Refuse or disable permission and confirm calendar and management alternatives remain visible.

## Notification Categories

- Booking confirmation
- 24-hour reminder
- Cancellation
- Reschedule
- Attendance confirmation
- Consent-based waitlist offer

## Privacy and Authorization

- Subscriptions are bound to the appointment or waitlist management-token hash and tenant profile ID.
- The browser sends the original management token only to the server route; the server hashes it before database lookup.
- Notification payloads contain no customer name, phone, management credential or appointment attendee details.
- Closed-browser clicks use an opaque `subscriptionId` and an HttpOnly token-hash cookie; the server validates both before resolving appointment or waitlist management data.
- Notification deep links open `/manage` and require the existing secure management credential fragment.
- Owner and customer push subscriptions use separate tables and channels.

## Meta and SMS

Meta, WhatsApp Cloud and SMS remain disabled. External Web Push delivery remains disabled until explicit environment approval.
