-- After the expected membership-audit failure, Phase 2A state must remain and
-- the synthetic membership must still be present (migration rolled back).
DO $membership_rollback_assertions$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                 WHERE tgrelid='public.appointments'::regclass
                   AND tgname='phase2a_appointment_write_barrier'
                   AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Membership rollback failed: Phase 2A write barrier was not restored';
  END IF;
  IF to_regclass('public.customers') IS NOT NULL
     OR EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema='public' AND table_name='appointments'
                  AND column_name IN ('customer_id','price_snapshot')) THEN
    RAISE EXCEPTION 'Membership rollback failed: Phase 2B objects survived';
  END IF;
  IF NOT pg_has_role('phase2b_auth_impersonator','authenticated','MEMBER') THEN
    RAISE EXCEPTION 'Membership rollback failed: synthetic membership changed';
  END IF;
END;
$membership_rollback_assertions$;