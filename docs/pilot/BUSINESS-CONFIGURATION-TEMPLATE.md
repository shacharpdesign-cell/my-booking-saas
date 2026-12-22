# Reusable Business Configuration Template

Copy this template once per assigned slot. Do not track names, phones, email addresses, or customer details in Git.

```text
Slot: 1 / 2 / 3
Status: UNASSIGNED
Business type: salon | trainer
Owner confirmation: pending
Owner email: REDACTED UNTIL APPROVED
Owner Auth User ID: NOT YET SUPPLIED

Business
Display name: NOT SUPPLIED
Public slug: NOT SUPPLIED
Address: NOT SUPPLIED
City: NOT SUPPLIED
Customer information: NOT SUPPLIED
Cancellation notice hours: NOT SUPPLIED

Salon only
Services:
- Name: NOT SUPPLIED
  Duration minutes: NOT SUPPLIED
  Price: NOT SUPPLIED
  Active: NOT SUPPLIED

Trainer only
Offerings:
- Name: NOT SUPPLIED
  Duration minutes: NOT SUPPLIED
  Price: NOT SUPPLIED
  Active: NOT SUPPLIED
Session mode: individual | group
Capacity: NOT SUPPLIED
Series schedule: NOT SUPPLIED

Weekly hours JSON
{
  "0": { "is_open": false, "start": "09:00", "end": "17:00" },
  "1": { "is_open": false, "start": "09:00", "end": "17:00" },
  "2": { "is_open": false, "start": "09:00", "end": "17:00" },
  "3": { "is_open": false, "start": "09:00", "end": "17:00" },
  "4": { "is_open": false, "start": "09:00", "end": "17:00" },
  "5": { "is_open": false, "start": "09:00", "end": "17:00" },
  "6": { "is_open": false, "start": "09:00", "end": "17:00" }
}

Acceptance
Owner login: pending
Owner isolation: pending
Public page preview: pending
Offerings/sessions: pending
Weekly schedule: pending
Cancellation policy: pending
Owner acceptance: pending
Activation approval: pending
```

## Validation rules

- Slug is lower-case alphanumeric and hyphens only, maximum 63 characters.
- Cancellation notice is an integer from 0 through 720 hours.
- Slot interval is 10, 15, 20, or 30 minutes for the existing booking schema.
- Salon duration is a positive integer.
- Trainer individual mode has capacity 1; group mode has capacity 2-200.
- Weekly hours use keys `0` through `6`; open days require `start < end`.
- Public profile display fields must contain genuine approved business information before activation.
