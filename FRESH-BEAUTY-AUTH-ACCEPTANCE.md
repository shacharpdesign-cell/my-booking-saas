# Fresh BEAUTY Auth Acceptance

Date: 2026-12-24

## Result

- PASS: new BEAUTY owner created through GoTrue `/auth/v1/admin/users`.
- PASS: new tenant profile/service setup completed through normal public schema SQL.
- PASS: original BEAUTY dataset preserved: 120 customers and 801 appointments.
- PASS: copied tenant: 120 customers and 801 appointments.
- PASS: normal password login returned authenticated.
- PASS: normal `/panel` browser login reached the owner dashboard.
- PASS: More menu improvement is present in private source as `activeView === 'more'` and exposes Smart Fill, services/treatments, waitlist and business settings.
- PARTIAL: mobile screenshots for Notifications were blocked by the Next.js development overlay in the Playwright capture; no forced clicks were used.
- Credentials scan: no `BeautySprint2026` occurrence was found in committed source text. The command returned no matches before timeout cleanup.

## Working URLs

- Owner: `http://127.0.0.1:3188/panel`
- BEAUTY public: `http://127.0.0.1:3188/beauty-sprint-20261224`

## Secure Credential File

`C:\secure-release\isolated-beauty-sprint-20261224-owner.txt`

## Auth and Tenant IDs

- Auth/profile UUID: `eec0c53d-c358-4394-b074-958716782b01`
- Email: `beauty-sprint-20261224@example.test`

## Original and Copied Data

- Original tenant: `d3000000-0000-4000-8000-000000000001` -> 120 customers, 801 appointments.
- New tenant: `eec0c53d-c358-4394-b074-958716782b01` -> 120 customers, 801 appointments.
