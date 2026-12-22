# Public Sales Demo

This project is browser-only and uses sessionStorage for synthetic businesses and bookings.
It does not connect to Supabase, Hosted databases, payments, SMS, WhatsApp automation or real customers.

## WhatsApp lead destination

The public sales demo opens an official WhatsApp click-to-chat link for the authorized MyBooking sales number:

- Display number: `0545810415`
- International number: `972545810415`
- URL: `https://wa.me/972545810415`

The landing page, customer demo, and owner dashboard add a Hebrew inquiry message and may include the entered business name and selected industry. The visitor reviews and sends the message manually; no personal information is transmitted or stored by the demo.

This project does not use WhatsApp automation, WhatsApp Cloud API, or a paid provider.

## Candidate status

Candidate location: `sales-demo/`

The candidate includes browser-only notification and attendance simulation, an owner unread notification center, simulated reminders, cancellation/reschedule notifications, FIT capacity updates, and an interactive Smart Growth completion scenario. It remains undeployed to the public project until explicit approval.

Validated local routes:

- `/sales`
- `/sales/barber`
- `/sales/beauty`
- `/sales/wellness`
- `/sales/fitness` (normalized to the internal `fit` industry key)
- `/demo?industry=barber&sales=1&view=customer`
- `/demo?industry=beauty&sales=1&view=customer`
- `/demo?industry=wellness&sales=1&view=customer`
- `/demo?industry=fit&sales=1&view=customer`
- Owner equivalents with `view=owner`

Final local review server: `http://127.0.0.1:3203`

## Professional owner management

The owner view now provides dashboard ranges, daily/weekly calendar views, manual booking actions, customer profiles and search, actionable Smart Growth, notification navigation, and FITNESS timetable/participant controls. Every owner view is derived from the active browser-only synthetic business record.


Synthetic data layer:

- BARBER: 180 synthetic customers and six months of appointment activity.
- BEAUTY: 120 synthetic customers and six months of appointment activity.
- WELLNESS: 95 synthetic customers and six months of appointment activity.
- FITNESS: 150 synthetic customers, 420 monthly registrations, weekly capacity/timetable and participant/waitlist records.
- Every owner metric, customer history, notification, waitlist entry and Smart Growth recommendation is derived from the active business synthetic record.
- Booking, cancellation, reschedule, attendance, waitlist and FITNESS actions create deduplicated browser-only notification events.
- The notification center separates read status from operational action status, supports combined filters, mark-read/resolution actions and contextual navigation.
- Notification events persist with the active business in browser session storage and remain isolated by industry and business ID.
- Booking, cancellation, reschedule and notification actions mutate the active browser-only record.
- Reset restores deterministic seed records independently for each industry.

Final verification:

- Synthetic unit tests: 3/3 passed.
- Standalone Playwright: 10/10 passed, including notification filters, unread/read state, resolution and direct sales links.
- Standalone ESLint: passed after duplicate Beauty test ID cleanup.
- Standalone Next.js production build: passed.
- Standalone review screenshots: `../test-results/standalone-review/`.

## Lead delivery configuration

The public boutique form is fail-close. Configure these server-only environment variables for an authorized endpoint:

- `SALES_LEAD_ENDPOINT`
- `SALES_LEAD_AUTH_TOKEN`

Without `SALES_LEAD_ENDPOINT`, submission returns an unavailable status and never claims success.

No notification is genuinely sent. WhatsApp open links use `https://wa.me/972545810415` and require manual visitor action.
