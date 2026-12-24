# Atomic Booking INTERNAL_ERROR Fix

Date: 2026-12-24
Environment: isolated local Supabase/PostgreSQL only

## Result: PASS

## Captured root cause

- SQLSTATE: `42501`
- Exact PostgreSQL error: `permission denied for table personal_slot_locks`
- Trigger: `phase2_private.guard_personal_slot_lock`
- Context: executor appointment insert checked `public.personal_slot_locks` while the trigger ran with the caller role `booking_executor`.
- The wrapper caught this and returned `INTERNAL_ERROR`, hiding the SQLSTATE.

## Fix

- Changed `phase2_private.guard_personal_slot_lock()` to `SECURITY DEFINER`.
- Set ownership to `postgres` and granted execute only to `booking_executor`.
- Preserved the profile-ID and overlapping-range lock check.
- Did not grant broad `SELECT` access to `personal_slot_locks` or expose lock RLS tables to public roles.
- No booking wrapper, RLS, consent or concurrency logic was weakened.

## Fresh fallback verification

- Fresh canceled appointment created and canceled for `2027-01-03 16:30-17:15` local time.
- Fresh consented waitlist request: `d1840001-0000-4000-8000-000000000002`.
- Fresh offer: `181a8b3c-db39-4e32-8014-206720c8d2f2`.
- First acceptance: `ACCEPTED`.
- Repeated acceptance: `ALREADY_ACCEPTED`.
- Offer status: `accepted`.
- Request status: `fulfilled`.
- Exactly one scheduled refill appointment: `89d4c240-5b75-43eb-950b-c7449a4afe6b`.
- Calendar capture: `test-results/barber-fallback-refill-calendar-desktop.png`.

## Focused regression

- `lib/atomicBookingGuard.test.mjs`
- Result: 1/1 pass.

## Screenshot

- [Fresh fallback refill calendar](test-results/barber-fallback-refill-calendar-desktop.png)
