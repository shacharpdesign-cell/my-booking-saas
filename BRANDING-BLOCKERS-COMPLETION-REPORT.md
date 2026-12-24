# Branding Blockers Completion Report

## Status Summary

- Storage startup and migration ownership: PARTIAL FIX / BLOCKED
- Browser logo, cover and gallery lifecycle: BLOCKED
- Server quotas and concurrent/cross-tenant enforcement: PASS
- Authenticated profile column restriction: PASS
- Public booking through all six templates: PASS

## Storage

The isolated Storage service role root was diagnosed and corrected:

- `storage.migrations` is owned by `supabase_storage_admin`.
- The Storage API now uses `supabase_storage_admin` for database connections.
- The unique `storage.objects(name,bucket_id)` conflict index was created.
- Kong upstream name resolution was restored and the bucket route returned 200.

Remaining provider blocker:

- `SKIP_MIGRATIONS=true` is not supported by the installed Storage image.
- Restarting the provider re-enters the migration ledger and reports duplicate migration names.
- The exact provider startup error is: `duplicate key value violates unique constraint "migrations_name_key"`.
- Genuine browser image lifecycle could not be marked PASS because the provider remains stopped by migration-ledger state.

No hosted Storage or production write occurred.

## Server Quotas

- Logo: 150 KB and one logo.
- Cover: 400 KB and one cover.
- Gallery: 250 KB per image and six gallery entries.
- Business maximum: eight images and 2.5 MB.
- Concurrent reservation uses `pg_advisory_xact_lock(profile_id)`.
- Cross-tenant reservation is denied with 42501.
- Direct authenticated `storage.objects` insert/update/delete policy is removed; public read remains.
- Quota and limit test SQL passed in rolled-back transactions; synthetic rows remained 0 afterward.

## Protected Profile Fields

Authenticated table UPDATE was removed. Exactly these columns remain explicitly writable:

- `business_name`
- `address`
- `city`
- `customer_information`
- `accent_color`
- `business_description`
- `logo_url`
- `cover_url`
- `instagram_url`
- `facebook_url`
- `google_review_url`

Browser PATCH attempts returned 403 for:

- `slug`
- `business_status`
- `business_type`
- `weekly_hours`

## Public Booking Through Six Templates

Genuine browser UI bookings:

- TERRA: 201, confirmation success.
- NOIR: 201, confirmation success.
- LAVENDER: 201, confirmation success.
- LUXURY: 201, confirmation success.
- SOFT: 201, confirmation success.
- NATURAL: 201, confirmation success.

Beauty service UUID root fixed: the public route now accepts complete PostgreSQL UUID values instead of requiring RFC version/variant bits.

Screenshots:

- `test-results/public-template-terra-booking-mobile.png`
- `test-results/public-template-noir-booking-mobile.png`
- `test-results/public-template-lavender-booking-mobile.png`
- `test-results/public-template-luxury-booking-mobile.png`
- `test-results/public-template-soft-booking-mobile.png`
- `test-results/public-template-natural-booking-mobile.png`

## Remaining Blocker

Supabase Storage browser lifecycle remains blocked only by the isolated provider migration ledger duplicate-state. No provider bypass or direct database object insert was used to claim upload success.
