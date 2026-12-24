# Owner Dashboard Date Runtime Fix

## Status

**PASS**

## Root Cause

A notification for an appointment stores `notification_center_items.link_reference` as the appointment UUID.

The notification callback passed that UUID directly to `setSelectedDate(reference)`. `selectedDate` is expected to be a `YYYY-MM-DD` Jerusalem date key. Rendering then called `formatJerusalemDate(selectedDate)`, which attempted to parse an invalid string as `${uuid}T12:00:00Z` and threw `RangeError: Invalid time value` at the owner panel's date label.

## Fix

- Appointment notification references are now resolved to the matching appointment's `start_time`, converted with `jerusalemDateKey`.
- Date-only notification references remain accepted directly when already `YYYY-MM-DD`.
- Added shared owner date utilities that safely reject null, undefined, empty and malformed values.
- Fixed Jerusalem date-key conversion to format `Date` objects rather than the original raw value.
- Hardened `shiftDateKey`, `weekStarting`, `formatJerusalemDate`, and `formatJerusalemTime`.
- Valid appointment timestamps and records were not modified or deleted.

## Verification

- Focused tests: 4/4 PASS.
- Populated BARBER dashboard: no `pageerror`, no `Invalid time value` text.
- Populated BEAUTY dashboard: no `pageerror`, no `Invalid time value` text, including notification-to-calendar navigation.
- Existing Auth and booking result regressions remained passing.

No hosted database, full harness, deployment or unrelated product changes were performed.
