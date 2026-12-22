# MyBooking Production Release Checklist

## Release decision status

Release candidate: PREPARED, not approved for production execution.

## Migration inventory

Before production:

1. Confirm the current Supabase migration ledger.
2. Do not replay applied migrations.
3. Resolve migration-history baseline before any hosted push.
4. Approve a minimal ordered migration list.
5. Record migration hashes and pre/post objects.
6. Prepare a migration-specific rollback.

The notification operational-status migration is currently additive and local-prepared only:

- `supabase/migrations/20261226010000_notification_operational_status.sql`
- SQL assertion: `supabase/tests/notification_operational_status.sql`

Do not apply it hosted until staged approval and migration authority are recorded.

## Security gates

- Supabase Auth required for owner mutations.
- Profile and business IDs derived from authenticated identity.
- RLS cross-tenant reads and writes rejected.
- Booking overlap and capacity protection remains enforced by RPCs.
- Pilot write gate remains disabled until separate approval.
- Meta real delivery remains disabled.
- Service-role credentials remain server-only.
- Browser-only variables contain no database service credentials.
- Scheduler secret never appears in browser bundles.
- Customer phones are not placed in public sales demo datasets.

## Application gates

- Production build passes.
- Main lint/typecheck passes.
- Migration artifacts pass local disposable SQL assertions.
- Focused owner and public API tests pass.
- Sales demo public alias remains separate.
- Public booking and customer cancellation paths are available only as approved.

## Monitoring and recovery

Before activation:

- HTTP and API error alerts configured.
- Database saturation and slow-query alerts configured.
- Auth failure monitoring configured.
- Scheduler retry/dead-letter state monitored.
- Public booking conflict alerts reviewed.
- Backup status verified and one restore rehearsal documented.
- Deployment owner and on-call recovery owner identified.

Rollback:

1. Stop traffic or set maintenance mode if required.
2. Disable pilot writes.
3. Disable real Meta delivery if activated.
4. Redeploy the previous production deployment.
5. Use migration-specific rollback only if the migration authority approves it.
6. Preserve audit, booking and customer records.
7. Record the incident and recovery state.

## Launch exclusions

Not active in this release package:

- Payments
- Invoices
- SMS
- Marketing contact automation
- Meta real delivery
- Pilot writes
- Public sales demo main-application deployment
