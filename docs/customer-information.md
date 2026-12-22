# Customer information and business location

The owner edits `profiles.address` (existing), `profiles.city` (100 characters),
and `profiles.customer_information` (3,000 characters) under My Business. Address
is limited to 300 characters. Empty values clear the public display; the public
information section is absent for null, empty, or whitespace-only content.
React renders this content as escaped text with `white-space: pre-wrap`.

Saving validates the current authenticated user, filters by that user's ID, and
uses the existing owner-only profile SELECT/UPDATE RLS policies. No privileged
key is used in the browser. The public catalog returns only the additional
display fields; service filtering and all booking/cancellation functions remain
unchanged. The form's notes do not modify the enforced cancellation policy.

## Database deployment

Repository documentation records that
`supabase/migrations/20260930193000_business_customer_information.sql` was
applied to Production on 2026-09-30 through the Supabase Management API after a
rollback-only dry run. The supplied hosted catalog inventory contains its
schema markers, but no primary execution receipt was found and the migration
history table is absent. Treat the deployment as a documented claim, not
independently verified execution. Preserve the historical SQL and do not replay
it or create a history row from the documentation or schema fingerprint.

The pilot release uses the isolated forward-only workdir documented in
[`supabase/audits/PILOT-SCHEMA-BASELINE-RELEASE.md`](../supabase/audits/PILOT-SCHEMA-BASELINE-RELEASE.md).
It excludes this migration and does not fabricate baseline history. Never run
`supabase db push` from the repository root while the remote history is absent.

The migration preserves the catalog's restricted `booking_executor` owner and
existing execute grants. Temporary CREATE/SET privileges are removed in the same
transaction; the original administrator membership remains intact. The previous
frontend is compatible with the extended catalog response.

## Validation

- `npm run lint` and `npm run build` pass.
- `supabase/tests/business_customer_information.sql` uses synthetic users and
  rows inside a rolled-back transaction to verify owner updates, denied foreign
  and anonymous updates, public reads, length limits, line breaks, and clearing.
- Browser checks with mocked records cover save/reload, authentication changes,
  error feedback and retained drafts, HTML rendered as text, blank-section
  hiding, address/city navigation, mobile reflow, and axe checks on both views.

Run the SQL test with the same Management API query workflow; it makes no
persistent customer-data changes.
