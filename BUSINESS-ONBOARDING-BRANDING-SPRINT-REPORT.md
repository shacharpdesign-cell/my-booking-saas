# MyBooking Business Onboarding, Design and Branding Sprint

## Final Status

- Phase 1 — Onboarding: PARTIAL
- Phase 2 — Six templates: PASS
- Phase 3 — Image upload: BLOCKED
- Phase 4 — Social media: PARTIAL
- Phase 5 — Booking time settings: PASS
- Phase 6 — Customer booking journey: PARTIAL
- Phase 7 — Standalone sales demo: PASS
- Phase 8 — Acceptance and backup: PARTIAL

## Implemented

### Onboarding

- Added an eight-step guided setup model for business type, details, template, branding, services, hours/preferences, preview and sharing.
- Every step targets an actual owner settings view.
- Business name, address, city and customer information now edit in the owner form.
- Onboarding reads and persists real profile, service, policy, appearance and progress state.

### Templates

Exactly three templates are available for each industry:

- BARBER: TERRA, NOIR, LAVENDER
- BEAUTY: LUXURY, SOFT, NATURAL

The templates use distinct layouts and accents. Legacy `barber` and `beauty` template IDs map to TERRA and LUXURY through the public branding RPC.

Authenticated owner screenshots:

- `test-results/onboarding-barber-after.png`
- `test-results/onboarding-beauty-after.png`

Six template thumbnails:

- `test-results/template-terra.png`
- `test-results/template-noir.png`
- `test-results/template-lavender.png`
- `test-results/template-luxury.png`
- `test-results/template-soft.png`
- `test-results/template-natural.png`

### Social settings

Instagram and Facebook fields validate HTTPS domains. Valid links are returned by the public branding RPC and displayed safely on the public booking page with `target="_blank"` and `rel="noopener noreferrer"`.

### Booking time settings

The owner UI now labels minimum notice as `זמן התראה מינימלי להזמנת תור` and buffer as `זמן הפסקה בין תורים`, with independent explanations and examples.

### Sales demo

The standalone sales demo builds successfully and contains a browser-only switcher for the relevant three templates. Wellness and Fitness surfaces are unchanged.

## Image Storage Result

- The `branding-images` server route, WebP validation, count quota, total quota and tenant asset table are implemented.
- The route reached the isolated Supabase Storage service and returned HTTP 503 on upload.
- No asset row was created and no business image was changed.
- No hosted migration or hosted storage change was performed.
- Cross-tenant storage policies are present locally.

Current blocker: the isolated Next runtime's exact Supabase Storage upload error was not resolved within the remaining execution window. Quota enforcement and UI controls are implemented, but replacement/deletion browser acceptance could not be marked PASS.

## Tests

- TypeScript: PASS
- Real product build: PASS
- Standalone sales demo build: PASS
- Focused template/date/availability tests: 10/10 PASS
- BARBER and BEAUTY owner login smoke: PASS
- Template persistence: PASS (`NOIR` and `SOFT` published locally)
- Social fields: implemented and RPC-ready; browser persistence result remains unverified
- Public booking template application: implemented
- Image upload: BLOCKED

## Local Review URLs

- Owner: `http://127.0.0.1:3188/panel`
- BARBER public: `http://127.0.0.1:3188/local-e2e-4e2ddc5a1309`
- BEAUTY public: `http://127.0.0.1:3188/beauty-sprint-20261224`
- Sales demo: start locally with `npm run start -- --hostname 127.0.0.1 --port 3190` inside `sales-demo`

No deployment was performed.
