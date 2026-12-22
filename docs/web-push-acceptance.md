# Web Push VAPID and Physical-Device Acceptance

## External Activation Gate

Web Push remains disabled until every activation item is approved:

1. Generate a VAPID key pair locally:

```powershell
node -e "import('web-push').then(({generateVAPIDKeys})=>console.log(JSON.stringify(generateVAPIDKeys(),null,2)))"
```

2. Set these server-only environment variables in the approved deployment environment:

```text
VAPID_PUBLIC_KEY=<public key>
VAPID_PRIVATE_KEY=<private key>
VAPID_SUBJECT=mailto:admin@example.com
WEB_PUSH_EXTERNAL_DELIVERY_ENABLED=true
NOTIFICATION_SCHEDULER_SECRET=<existing secret>
```

- Never add `VAPID_PRIVATE_KEY` or `NOTIFICATION_SCHEDULER_SECRET` to `NEXT_PUBLIC_*` variables.
- The public key may be returned by `/api/push/vapid-public-key`.
- `PILOT_MAINTENANCE_MODE=true` must continue to block all scheduler and test delivery.
- `WEB_PUSH_EXTERNAL_DELIVERY_ENABLED` defaults to disabled even when VAPID keys exist.
- Apply `20261227010000_web_push_pwa.sql` to Supabase only after migration-history approval.
- Do not run Supabase push or deploy until explicitly approved.

## Android / Chrome Physical Acceptance

Use HTTPS and a real Android Chrome profile.

1. Open `/panel` and authenticate as an owner in the approved staging environment.
2. Open Communication Settings and confirm the Web Push section reports VAPID state.
3. Tap "הפעלת התראות במכשיר" and approve the browser permission prompt.
4. Confirm one active device appears in the device list.
5. Repeat with a second Chrome profile or Android device and confirm both devices appear.
6. Send a test notification. Confirm both active devices receive it and one success does not suppress the other.
7. Tap the notification and confirm `/panel` opens only while authenticated.
8. Remove one device and confirm it disappears and is revoked.
9. Sign out and confirm the current browser Push subscription is unsubscribed and revoked.
10. Sign in to another owner account and confirm the prior account's subscription does not receive notifications.

## iPhone / iOS Safari Physical Acceptance

Use HTTPS, iOS 16.4 or later, and Safari on the physical device.

1. Open `/panel` and authenticate in Safari.
2. Use the browser Share action and choose "Add to Home Screen".
3. Open MyBooking from the Home Screen icon.
4. Open Communication Settings and tap "הפעלת התראות במכשיר".
5. Approve notification permission in iOS Settings/Safari if prompted.
6. Confirm the device appears in the owner device list.
7. Send a test notification. Confirm receipt while the app is closed, in the background, and when open.
8. Tap the notification and confirm authentication and tenant authorization are enforced.
9. Remove the device and confirm revocation.
10. Sign out and confirm no later push is received on that account/device pair.

## Physical Acceptance Evidence

Record:

- Device model and OS/browser versions
- Owner account and tenant ID alias
- Permission state before and after activation
- Subscription ID or redacted endpoint fingerprint
- Test notification delivery timestamp for every active device
- Deep-link authentication result
- Logout/account-switch cleanup result
- Screenshot of device list and notification

Do not record endpoint keys, VAPID private key material, access tokens or customer phone numbers.
