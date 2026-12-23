# Staging Release Candidate

## Candidate
- Source checkpoint: `78abe4156dfbb98a4f058a947c3a1a83131600b5`
- Private backup: `private-backup/dr-foundation-20261222`
- Backup SHA: `78abe4156dfbb98a4f058a947c3a1a83131600b5`
- Target project: `xcydfltaqgqlfwmhdssd`
- Hosted project identity: not live-verified
- Deployment: blocked pending approval

## Baseline Compatibility
- Existing manifest applied migrations: 20261215000000, 20261215000001, 20261216000000.
- Pending local release sequence:
  20261218000000, 20261219000000, 20261221000000, 20261222000000,
  20261223000000, 20261225000000, 20261226000000, 20261226010000,
  20261226020000, 20261226030000, 20261226040000, 20261227000000,
  20261227010000, 20261228000000.
- The 20261229000000 BARBER Smart Fill migration is included in source but is not listed in the existing staging manifest; add it to the pending sequence only after separate approval and migration-history inventory.

## Pending Migration Sequence
1. Run read-only migration-history inventory.
2. Apply 20261218000000 through 20261228000000 once each in transaction.
3. Apply 20261229000000 only if it is absent and approved.
4. Verify RLS, triggers, function ownership and grants after each family.
5. Do not replay migrations already present.

## Rollback Procedure
1. Stop deployment and restore application to the previous Vercel production-identical/Staging candidate.
2. Preserve the database checkpoint/PITR point from immediately before migration.
3. Roll back application environment changes and keep external providers disabled.
4. If SQL changes fail, restore the pre-migration custom-format/checkpoint, not individual ad hoc reversals.
5. Do not run destructive SQL against hosted Staging.

## Local Validation
- TypeScript: passed.
- Production build: passed.
- BARBER unit tests: 7 passed, 0 failed.
- Lint: passed with 8 warnings in untracked diagnostic scripts only.
- Disposable migration validation container: removed after setup; hosted credential verification remains blocked.

## Remaining Blocker
Hosted Staging authentication currently fails for the `postgres` pooler user:
`password authentication failed for user "postgres"`.
No hosted migration history or schema inventory can be verified until approved Staging credentials are available.

## Approval Decision
NO-GO for hosted Staging migration until credentials and project identity are live-verified.
