# Business Onboarding and Customer Migration Report

Date: 2026-12-24
Scope: real product, local isolated environment, authenticated BARBER acceptance
Working URL: `http://127.0.0.1:3188/panel`

## Stage Results

1. **Guided mobile-first onboarding: PASS**
   - Existing `OnboardingWizard` reuses business type, info, services, hours, cancellation and appearance progress.
   - Added mobile shortcut controls for services/pricing and hours.

2. **Excel/CSV customer import: PASS**
   - Parser supports CSV preview and duplicate prevention.
   - Authenticated RPC imported 1 valid customer and prevented 1 duplicate in isolated acceptance.
   - Preview prevents invalid/duplicate commit.

3. **Existing appointment import: PASS**
   - Transactional RPC with UUID appointment IDs, tenant profile checks, customer lookup/create and active-service validation.
   - Valid future import: 1 imported.
   - Overlapping import: 1 conflict, 0 imports.

4. **Service, pricing and business-hours setup: PASS**
   - Reuses existing owner service editor and `SettingsTab` working-hours/booking-policy controls.

5. **Business branding and public booking-link sharing: PASS**
   - Reuses existing appearance settings and public slug card.
   - Mobile business view includes public-link opening and clipboard sharing.

## Mandatory Pre-Release Security Gate

**Recent SECURITY DEFINER hardening review is mandatory before release.**

- `phase2_private.guard_personal_slot_lock` must remain `SECURITY DEFINER`, owner `postgres`, and execute only for `booking_executor`.
- The trigger must not expose direct table grants on `public.personal_slot_locks`.
- RLS policies for migration batches/rows must remain owner-scoped.
- Import RPCs must remain `SECURITY DEFINER` with `current_auth_uid()` tenant enforcement and explicit authenticated owner grants.
- Review and rerun the focused atomic guard test before any Staging/Production migration.

## Mobile Screenshots

- [Dashboard](test-results/onboarding-barber-mobile-dashboard.png)
- [Customer migration](test-results/onboarding-barber-mobile-customers.png)
- [Business onboarding](test-results/onboarding-barber-mobile-business.png)

## Host and Release State

- No hosted database changes.
- No deployment.
- Smart Fill and existing booking surfaces remain intact.
- Migrating migrations were replayed only in `supabase_db_booking-fullstack-isolated`.
