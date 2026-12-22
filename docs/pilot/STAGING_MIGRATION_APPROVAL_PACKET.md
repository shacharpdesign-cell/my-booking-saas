# Staging Migration Approval Packet

Status: PREPARED — NOT APPROVED — NO HOSTED WRITE PERFORMED

## Target

- Supplied Staging project ref: `xcydfltaqgqlfwmhdssd`
- Read-only PostgreSQL check: PostgreSQL 17.11
- Live Supabase control-plane project name/ref verification: **required before approval**
- Hosted database, data and migration history: **not modified**

## Read-only baseline findings

- `supabase_migrations.schema_migrations` is absent.
- Profiles exist with `business_type` constrained to `barber, trainer`.
- Beauty forward tables are absent.
- Forward-foundation tables are absent.
- Existing trainer tables, registrations, tokens, functions, RLS and pilot write gates are present.
- `btree_gist` is in `extensions`, version 1.7.
- Pilot writes are false in `phase2_private.pilot_control`.
- Relevant write triggers are enabled.
- `booking_executor` and `booking_api` exist with the recorded least-privilege roles.
- Forward 202612160 customer-reschedule functions reference the existing `phase2_private.trainer_registration_tokens.token_hash` column.

## Exact forward migration sequence

1. `20261215000000_full_product_foundations.sql`
2. `20261215000001_multi_working_intervals.sql`
3. `20261216000000_beauty_group_fitness_types.sql`

The duplicate `20261215000000_multi_working_intervals.sql` filename was renamed locally to `20261215000001_multi_working_intervals.sql` to prevent duplicate version prefixes.

## Intended database changes

- Full foundations: availability exceptions, booking policies, staff, CRM notes/history, onboarding/appearance, notification, payment/subscription, support, data requests and custom-domain relations.
- Multi-working intervals: forward weekly-hours validation and resolver support.
- Beauty/group-fitness: allow Beauty in profile business-type constraints and appointment guard, replace platform-admin creation compatibility, and add token-hash customer trainer reschedule details/alternatives/rescheduling functions.

No real provider credentials, customer data, seeds or production migration repair statements are included.

## Recovery procedure

- Stop on any SQL error or unexpected owner/ACL/RLS/dependency mismatch.
- Do not use `--include-all`, migration repair or history deletion.
- Create schema, data and role dumps only after written approval and target identity verification.
- Hash and isolate every dump.
- If a migration fails transactionally, verify no migration-history row was inserted and no partial schema change remains.
- Restore or forward-correct only after separate approval; do not replay earlier committed migrations.
- Retain prior committed Staging stages and stop acceptance on unresolved drift.

## Explicit approval required

Approve only the three files listed above against project ref `xcydfltaqgqlfwmhdssd`, after live control-plane project identity verification and logical backup approval.

Temporary pilot-write activation is not included in this approval. It requires separate approval and immediate restoration.

## Artifact hashes

- `20261215000000_full_product_foundations.sql`: `D61BE436DFD5FEB5381019DD9C17EDD3BC4F4651E6DD306FAEF8A9F569A779B3`
- `20261215000001_multi_working_intervals.sql`: `6A5F04AA48889E4C8EAFE9503CD14B17722F6FB9814043A886AA248FE7DEE628`
- `20261216000000_beauty_group_fitness_types.sql`: `30734C94DFD64B63C72C5CA6835889B0D81EC524A68F8D57194B264A73423A4C`

## Pre-pilot item

The existing Vercel automation-bypass entry remains and must be removed through the authenticated Vercel dashboard before pilot activation. It was not created or used as part of this migration preparation.

## Package

- `C:\secure-release\staging-forward-approval-20261216`
