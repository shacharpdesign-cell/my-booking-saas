# Studio Luma Demo

## Public demonstration

- Verified live interactive demo: <https://my-booking-blw37kzgb-yair20.vercel.app/demo>
- Release candidate: exact `/demo` and demo-business source; Next.js typecheck/build validated without suppressed build errors
- Public booking route: `/studio-luma-demo`
- Deployment environment: Vercel Preview, Standard Protection enabled
- Business identity: Studio Luma
- Type: fictional salon / hair studio
- Location label: Tel Aviv, Israel
- Status: DEMO, booking disabled

## Public services

| Service | Duration | Example price |
|---|---:|---:|
| תספורת נשים | 60 minutes | ₪180 |
| תספורת גברים | 30 minutes | ₪90 |
| פן ועיצוב שיער | 45 minutes | ₪120 |
| צבע שורשים | 90 minutes | ₪260 |
| צבע מלא | 120 minutes | ₪420 |
| טיפול ושיקום שיער | 60 minutes | ₪220 |

These are fictional demonstration values.

## Working schedule

- Sunday: 09:00-13:00 and 14:00-18:00
- Monday-Thursday: 09:00-18:00
- Friday: 09:00-14:00
- Saturday: closed
- Booking interval: 30 minutes
- Cancellation policy: 24 hours
- Timezone: Asia/Jerusalem

## Industry booking experiences

The `/demo` setup and customer views include an **עיצוב עמוד ההזמנות** industry selector with three complete presentation experiences:

- **BARBER / HAIR STUDIO:** warm ivory editorial hero, locally composed salon visual, editorial service catalog, integrated date/time scheduler, minimal client details, and elegant confirmation state. Suitable for women's salons, men's barbershops and unisex studios.
- **BEAUTY:** warm ivory and taupe editorial skin-clinic experience with treatment catalog, split-hour scheduling, professional information, and elegant confirmation. Suitable for cosmetology and skincare businesses.
- **FIT:** graphite and lime schedule cards for fitness sessions and available-capacity registration.

All industries share the isolated demo state and split-hours/conflict rules. Barber and Beauty use the same appointment engine. FIT uses a simulated session-registration state and does not call real trainer APIs.

Desktop/mobile screenshots:

- `test-results/studio-luma-barber-desktop.png` and `studio-luma-barber-mobile.png`
- `test-results/studio-luma-hair-studio-success-desktop.png` and `studio-luma-hair-studio-success-mobile.png`
- `test-results/studio-luma-beauty-desktop.png` and `studio-luma-beauty-mobile.png`
- `test-results/beauty-clinic-desktop.png` and `beauty-clinic-mobile.png`
- `test-results/beauty-clinic-success-desktop.png` and `beauty-clinic-success-mobile.png`
- `test-results/demo-admin-created-businesses-desktop.png`

## Beauty business isolation

Created Beauty businesses use their own name, contact, address, treatment catalog, durations and prices. The client preview follows the active business, and switching between two independently created Beauty businesses does not reuse the other clinic's first service or address.
- `test-results/studio-luma-fit-desktop.png` and `studio-luma-fit-mobile.png`

## Public behavior

The public page presents a DEMO notice and blocks the booking submit action. Availability is presented as sample read-only demonstration slots. It does not create appointments or customer records.

The `/demo` hub is an isolated browser-session experience. It provides guided setup, customer booking, owner calendar, conflict, cancellation, availability restoration, reset, and platform-admin views. State is stored only in `sessionStorage` and is not sent to Supabase or application APIs.

The database has no `public.profiles` row and no `public.services` rows for `studio-luma-demo`. Pilot writes remain disabled.

## Presenter walkthrough

1. Open the verified live URL and authenticate through Vercel Standard Protection.
2. Start in **הגדרת העסק** and demonstrate adding or editing intervals. Sunday uses `09:00-13:00` and `14:00-18:00`; `13:00-14:00` is a closed break. Compare BARBER, BEAUTY, and FIT under **עיצוב עמוד ההזמנות**.
3. Switch templates during the same session and confirm the selected service, date, time, customer fields, and appointments remain unchanged.
3. Open **צד לקוח**, select a future Sunday, and verify that `13:00`/`13:30` are absent and `14:00` is available.
4. Choose `09:00` or `14:00`, then confirm **אישור הזמנה דמו**. The booking appears only in browser session state and cannot span the break.
5. Return to the customer view and verify `09:00` is no longer offered while the first appointment is scheduled.
6. Open **לוח הבעלים** and confirm the fictional customer, time, service, and booking reference.
7. Use **ביטול דמו**, then return to the customer view and verify `09:00` is available again.
8. Open **בדיקת התנגשויות** for the conflict summary, then open **מבט מנהל פלטפורמה** for the fictional platform overview.
9. Use **איפוס הדגמה** to restore the initial browser session.

All displayed customers, appointments, services, prices, and availability are fictional. The `/demo` page makes no API, Supabase, administration, or database-write requests.

The Beauty clinic presentation uses licensed Unsplash editorial photography. The image is credited in the page, and no professional credentials, reviews or treatment outcomes are fabricated.

## Demo business creation

- Open `/demo` and select **5. מבט מנהל**.
- Choose **הוסמת עסק דמו** to create a hair salon, beauty business or trainer business.
- Enter name, page slug, contact email and optional address, then choose a template.
- The business appears in the demo admin list and remains after refresh because it is stored in browser `sessionStorage`.
- Use **לוח הבעלים** to open the selected business owner view or **עמוד לקוח** to open its booking experience.
- Barber and Beauty bookings can be created, rescheduled and cancelled in the demo. FIT uses isolated simulated session registrations and cancellation.
- Multiple demo businesses keep their own business identity and appointment/registration state. Salon, beauty and FIT data do not cross-leak.

Root cause resolved: the old demo admin view was static and the real `/admin` route required Hosted authorization/API data. The P0 fix adds a separate browser-only demo business registry; it does not weaken real admin authorization or pilot gates.

Verified Preview deployment: <https://my-booking-dps9865uf-yair20.vercel.app/demo>

## Demo owner access

A disposable Supabase Auth identity is used only for dashboard demonstration. Its credential file is protected outside Git at `C:\secure-release\studio-luma-demo-owner.json` (not stored in the repository). The account uses server-controlled `app_metadata` fields: `demo_owner=true`, `demo_business_slug=studio-luma-demo`, `demo_environment=xcydfltaqgqlfwmhdssd`, and the exact demo owner Auth UUID. Editable `user_metadata` is not accepted for authorization.

The owner dashboard presents static Studio Luma demo data and explicitly says that real changes and bookings are disabled. The account is not a platform administrator and has no real customer or appointment records.

## Reset or removal

- Remove the protected credential file after demonstration access is no longer needed.
- Delete the disposable Auth identity through approved Staging administrative access.
- Remove the static demo UI entry only when it is no longer needed.
- Do not create database profile, service, appointment, customer, or trainer rows as part of demo reset.

## Reuse for a genuine pilot

Replace the static demo metadata with a real owner identity and approved business record, then follow `PILOT-ACCEPTANCE-CHECKLIST.md`. Pilot writes must remain disabled until separate explicit activation approval.
