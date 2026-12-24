# BEAUTY Authentication Root Resolution

Date: 2026-12-24

## Exact Root Cause

The original BEAUTY identity was not the primary failure. The first verified failing boundary was the browser runtime:

1. `.env.local` did not align browser/server local configuration.
2. CSP did not permit `http://127.0.0.1:55421/auth/v1/user`, producing browser `Failed to fetch`.
3. Signup route confirmation code referenced `url` before it was defined, producing `ReferenceError: url is not defined` and 503 signup.
4. Local GoTrue was configured with mail confirmation disabled? Verification showed fresh signup followed by 401 until supported admin confirmation; the signup route now confirms local users through the service-role admin API.

## Permanent Fix

- `.env.local` aligns to `http://127.0.0.1:55421` and sets `PHASE2_LOCAL_SUPABASE_URL`.
- Next CSP permits isolated loopback Supabase origins.
- Signup route now defines `url`/`anonKey` in scope and uses supported GoTrue Admin confirmation only for isolated local signup.
- Server confirmation uses server-only `SUPABASE_SERVICE_ROLE_KEY`; no auth tables or identities are patched manually.
- Browser `setSession` diagnostic is retained only with sanitized error logging.

## Authentication Probe Results

- Existing BARBER: PASS, 200 login.
- Existing BEAUTY: PASS, 200 login.
- Fresh BARBER signup: PASS, 200 signup.
- Fresh BEAUTY signup: PASS after route fix, immediate login 200.
- Normal fresh BEAUTY browser login: PASS and `/panel` rendered.
- Session localStorage contained `sb-127-auth-token`.
- Onboarding RPC: PASS.
- Service creation: PASS in browser.
- Logout/relogin: attempted; public booking step did not complete due no available slot.

## Public Booking Blocker

The public booking flow reached date selection for both 2026-12-26 and 2026-12-25, but no time button became visible. Maximum two date corrections were attempted. Exact SQL/HTTP blocker not confirmed beyond `No available slot returned` UI behavior.

## Tenant and Data

- Original BEAUTY profile: 120 customers and 801 appointments.
- Fresh Browser BEAUTY profile: verified in `/panel`.
- No cross-tenant access was introduced.
- RLS and booking constraints remain unchanged.

## Working URLs

- Owner: `http://127.0.0.1:3188/panel`
- Public booking: `http://127.0.0.1:3188/beauty-browser-my1uwoxf`
- Clean server: `http://127.0.0.1:3211/panel`

## Secure Credential File

`C:\secure-release\isolated-beauty-browser-owner.txt`

## Validation

- 4 focused auth/persistence tests passed.
- Final build passed.
- TypeScript passed.
- Lint passed on touched Auth/panel files.
- CSP live header includes `http://127.0.0.1:*` and `http://localhost:*`.

## Remaining Blocker

Public booking has no visible slot for tested dates. Logout/relogin and public/owner calendar completion remain PARTIAL pending slot availability or a valid future date.
