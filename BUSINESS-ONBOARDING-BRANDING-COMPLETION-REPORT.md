# MyBooking Onboarding and Branding Completion Report

## Status Summary

- Supabase Storage service: BLOCKED
- Browser image upload/replacement/deletion: BLOCKED
- Server storage limits and direct-bypass policy: PASS
- Onboarding and social persistence: PASS
- Public six-template verification: PASS
- Minimum notice and buffer behavior: PASS
- Migration ordering: PASS/PARTIAL

## 1. Supabase Storage 503

Exact provider route failure: Kong returned `{"message":"name resolution failed"}` for `/storage/v1/*` because no `supabase_storage_booking-fullstack-isolated:5000` container existed.

The Storage API container was then launched locally. It reached startup migration validation and stopped with:

`Migration failed. Reason: permission denied for table migrations`

Sanitized provider startup error: `permission denied for table migrations`.

Verified:

- Storage API container: started and registered on the isolated Docker network.
- Direct `/storage/v1` route: blocked by missing upstream resolution before launch and migration permission afterward.
- Bucket `business-branding`: public, 400 KB bucket file limit, WebP MIME allowlist.
- Policies: public read remains; direct authenticated Storage write policy is removed.
- Service-role key and public URL: configured locally.
- No hosted Storage, Staging or production change occurred.

Browser upload/replacement/deletion is not claimed PASS because the isolated provider remains blocked.

## 2. Server Storage Quotas

Implemented and tested through `public.branding_asset_reserve`:

- Logo: one asset, 150 KB maximum.
- Cover: one asset, 400 KB maximum.
- Gallery: six-image maximum.
- Business: eight-image maximum.
- Business: 2.5 MB total maximum.
- Cross-tenant reservation: rejected with `42501 Cross-tenant branding asset access denied`.
- Logo over-limit: rejected with `Logo limit exceeded`.
- Eight-gallery-image attempt: rejected with `Eight images maximum`.
- Six 400 KB synthetic assets plus a logo: rejected with `2.5 MB storage quota exceeded`.
- Synthetic quota rows were rolled back; no test asset remains.
- Concurrent uploads use PostgreSQL advisory locking keyed by profile ID.
- Direct authenticated Storage writes are denied because no insert/update/delete policy exists for `storage.objects`; public read remains.

## 3. Onboarding and Persistence

Verified through browser and PostgreSQL:

- BEAUTY business name persisted as `BEAUTY Sprint 20261224` after reload.
- Instagram persisted: `https://instagram.com/mybooking_test`.
- Facebook persisted: `https://facebook.com/mybooking.test`.
- NATURAL template persisted and published.
- BARBER NOIR template persisted and published.
- The 403 root was missing `authenticated` UPDATE privileges on `public.profiles`; the migration now grants required profile columns.
- Appearance logo/cover columns were added to the migration after the save upsert revealed the missing schema.

## 4. Public Templates

Actual public `/[slug]` pages were loaded at 390px for all six templates. No browser page exceptions occurred.

Screenshots:

- `test-results/public-template-terra-mobile.png`
- `test-results/public-template-noir-mobile.png`
- `test-results/public-template-lavender-mobile.png`
- `test-results/public-template-luxury-mobile.png`
- `test-results/public-template-soft-mobile.png`
- `test-results/public-template-natural-mobile.png`

## 5. Minimum Notice and Buffer

The public safe-slot primitive now independently applies:

- `lead_time_minutes`: slots before now plus the notice are removed.
- `buffer_minutes`: existing appointments reserve their surrounding buffer before and after the appointment.

Verified locally:

- Notice-only 720 minutes: no available slots on the test date.
- Buffer-only 30 minutes: 09:00 and adjacent blocked slots removed; 10:30 became the next result.

## 6. Migration Ordering

- Existing `20261232000000_beauty_behavioral_smart_fill.sql` remains unchanged and replay-safe.
- Invalid unapplied `20261234000000_branding_social_storage.sql` was renamed to `20261225100000_branding_social_storage.sql`.
- The 20261225 migration is a valid sortable filename and contains additive branding/storage/onboarding columns only.
- No hosted migration history was rewritten or replayed.

## Working URLs

- Owner: `http://127.0.0.1:3188/panel`
- BARBER public: `http://127.0.0.1:3188/local-e2e-4e2ddc5a1309`
- BEAUTY public: `http://127.0.0.1:3188/beauty-sprint-20261224`

## Remaining Blockers

- Browser Storage upload/replacement/deletion is blocked by isolated Storage API migration permissions.
- A fully deployed Supabase Storage provider is required outside this local harness.

No deployment or hosted write was performed.
