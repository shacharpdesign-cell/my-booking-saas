# BEAUTY Public Browser Booking Root Report

Date: 2026-12-24

## Status

**Genuine browser PASS**

## Captured Browser Failure Sequence

1. Initial browser submit:
   - URL: `http://127.0.0.1:3188/api/bookings`
   - Method: `POST`
   - Status: `503`
   - Sanitized response: `{"error":"שירות ההזמנות אינו מוגדר כראוי."}`
   - Cause: the local app process was outside Vercel and `getTrustedClientIp()` returned `null`.

2. After the loopback client-address fix:
   - Status: `503`
   - Sanitized response: `{"error":"שירות ההזמנות אינו זמין כרגע."}`
   - Server exception: `CERT_HAS_EXPIRED`
   - Cause: the disposable isolated PostgreSQL TLS certificate was expired.

3. After TLS repair:
   - Status: `400`
   - Sanitized response: `{"error":"יש להזין מספר נייד ישראלי תקין."}`
   - Cause: synthetic test numbers in the browser diagnostic were not accepted by the production parser.

## Browser Payload Versus Successful SQL

The public UI sent:

```json
{
  "slug": "beauty-browser-my1uwoxf",
  "serviceId": "17358487-d261-4fe5-9fc9-6e94697f1ab8",
  "localDate": "2026-12-28",
  "localStart": "09:00",
  "customerName": "BEAUTY UI GENUINE 20261228 0900",
  "phone": "0500000000"
}
```

The server normalizes the phone to `+972500000000` and calls:

```sql
SELECT public.booking_create(
  $1, $2::uuid, $3::date, $4::time, $5, $6, $7
) AS result_code
```

This matches the successful `booking_create` contract.

## Root Cause And Fix

The actual browser failure was initially a local runtime configuration bug, not a payload mismatch:

- `getTrustedClientIp()` returns `null` for non-Vercel runtimes.
- The booking route treated that as an unconfigured rate-limit service.
- The isolated server also had an expired disposable PostgreSQL CA/certificate.

The code fix in `app/api/bookings/route.js` adds a loopback client address only when `PHASE2_LOCAL_SUPABASE_URL` is explicitly `127.0.0.1:55421` or `localhost:55421`. Production remains header-only through `getTrustedClientIp`.

The route also logs a sanitized database failure class without exposing credentials or raw database errors.

## Genuine Browser Result

- HTTP status: `201`
- Response: `{"resultCode":"BOOKED","managementToken":"[sanitized]"}`
- Confirmation heading: `התור נקבע בהצלחה`
- Appointment ID: `408ca246-7114-4c80-a82d-a907e5081115`
- Date/time: `2026-12-28 09:00-10:00`
- Exactly one matching appointment row: `1`

No appointment was inserted manually.

## Owner Calendar

Owner login reached `/panel`. The owner calendar was advanced to 28 December 2026 and showed:

- `09:00-10:00`
- `BEAUTY UI GENUINE 20261228 0900`
- `+972500000000`
- `טיפול פנים לגמרי`
- Scheduled/awaiting attendance status

## Regression Results

Focused tests passed: `3/3`

- `lib/bookingResult.test.mjs`
- `lib/authEnvironmentRegression.test.mjs`
- `lib/beautySmartFill.test.mjs`

Authentication and Smart Fill implementation files were not modified.
