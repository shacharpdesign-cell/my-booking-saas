# Pre-Pilot Security Report

Date: 2026-12-15

Staging project: `xcydfltaqgqlfwmhdssd`
Secured Preview: `https://my-booking-3esgcvo4p-yair20.vercel.app`
Production project: `pgcfqexwnzbonydtyiey` (not accessed)

## 1. Encrypted communication — PASS

Controls:
- Staging application is HTTPS/Vercel TLS.
- HTTP requests are redirected to HTTPS with a 308 response.
- Supabase API URLs use HTTPS.
- PostgreSQL `booking_api` TLS checks use `verify-full` certificate identity verification outside application code.
- Server-only database credentials and CA are not referenced by browser source or application routes.
- API responses use `Cache-Control: no-store` where applicable and do not return raw database errors.

Evidence:
- Direct HTTPS demo route check returned Vercel protection redirect with HSTS; HTTP returned 308 to HTTPS.
- Hosted `booking_api` direct/pooler connections used the Staging TLS CA and restricted role.
- Source scan found no browser `SUPABASE_SERVICE_ROLE_KEY`, `BOOKING_DATABASE_URL`, `BOOKING_DATABASE_CA`, or booking secret references.

## 2. Access control — PASS

Controls:
- Demo-owner authorization uses exact server-controlled `app_metadata` fields and exact Staging project, email, slug, and UUID.
- Editable `user_metadata` is not read for demo-owner authorization.
- Platform-admin route verifies the bearer token with Supabase Auth and then calls `platform_admin_check()`.
- Admin invitation/status operations remain bearer-token protected and server-side.
- Normal owner/profile/service queries remain scoped to the authenticated user ID.

Evidence:
- `node --test lib/demoOwnerAuthorization.test.mjs` passed.
- Hosted negative test showed an ordinary authenticated user could set matching editable `user_metadata`, but received no `app_metadata` escalation and remained unauthorized.
- Admin route unit tests passed for unauthenticated/malformed authorization.

## 3. User and business isolation — PASS

Controls:
- Owner profile/service/appointment/customer UI queries remain scoped to `auth.getUser().id`.
- Cross-business ownership is checked after reads.
- Platform admin is separate from ordinary owner/booking roles.
- Studio Luma static demo fallback returns no real appointment, customer, service, or profile data.

Evidence:
- Existing owner/business isolation and non-admin rejection tests passed before this change.
- Hosted check found zero Studio Luma profiles/services/appointments.
- Demo owner unit test rejects ordinary users and mismatched identities.

## 4. Database access restrictions — PASS

Controls:
- `booking_api` has no direct table privileges over sensitive public tables.
- `booking_executor` has no public or phase2_private CREATE privilege.
- Browser roles cannot read pilot-control state.
- Security-definer functions are owned by `booking_executor`, use `search_path=pg_catalog`, and expose only required function EXECUTE grants.
- Booking API direct table access is excluded; application database operations use RPCs through `booking_api`.

Evidence:
- Pilot writes false.
- RLS enabled on profiles, services, appointments, customers, trainer sessions, registrations, and series.
- `booking_api` direct table privileges for profiles/appointments were false.
- `anon` and `authenticated` pilot-control table privileges were false.

## 5. Database security mechanisms — PASS

Controls:
- RLS remains enabled on relevant exposed tables.
- Appointment no-overlap and duration constraints remain validated.
- Trainer capacity and overlap triggers remain enabled.
- Booking/cancellation/registration SQL functions are transactional and use pilot-write checks.
- Pilot control is disabled and inaccessible to browser roles.

Evidence:
- Live PostgreSQL checks confirmed RLS, overlap/duration constraints, trainer capacity guards, and pilot gate state.
- Security-definer function owner/search_path catalog checks passed.
- No migration or grant change was performed.

## 6. Abuse prevention — PASS

Controls:
- Booking/trainer management routes reject malformed JSON and non-object JSON.
- Mutating routes now read and validate actual JSON byte length, including requests without a reliable `Content-Length`, and reject payloads above 16 KiB with HTTP 413.
- Trusted Vercel source IP parsing fails closed outside verified Vercel runtime and ignores `x-real-ip`.
- Cancellation tokens require exactly 64 lowercase hexadecimal characters.
- Business and customer field lengths remain bounded.
- Admin route rejects malformed bearer values and non-admin users server-side.
- API errors avoid raw database details and secrets.

Evidence:
- 8 focused unit tests passed: demo authorization, payload limits, trusted IP, platform-admin payload validation.
- Existing cancellation and concurrency evidence remains valid; no repeat suite was run.

## Critical / High issues remaining

CRITICAL: 0
HIGH: 0
MEDIUM: 0
- No outstanding application or database medium severity issue was confirmed in this pass.

LOW: 1
- Password recovery is rate-limited in local tests and was not proven end-to-end; it is not required for pilot login/logout.

## Implemented fixes

- `lib/demoOwnerAuthorization.mjs`
- `lib/demoOwnerAuthorization.test.mjs`
- `lib/requestLimits.mjs`
- `lib/requestLimits.test.mjs`
- `app/panel/page.js`
- `app/api/bookings/route.js`
- `app/api/trainer/bookings/route.js`
- `app/api/booking-management/route.js`
- `app/api/trainer/registration-management/route.js`
- `app/api/admin/businesses/route.js`
- `package.json`

## Deployment and activation gates

- Staging Preview deployed: `https://my-booking-3esgcvo4p-yair20.vercel.app`
- Pilot writes: disabled.
- Production: unchanged.
- Hosted database schema/grants: unchanged.
- Vercel automation-bypass count is zero; no external bypass blocker remains.

## Pilot security readiness

GO for security release gate. Application security fixes are deployed, pilot-write controls remain closed, and no critical/high issues remain.
