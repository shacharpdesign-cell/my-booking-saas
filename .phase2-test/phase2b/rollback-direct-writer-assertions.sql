-- After the expected role-audit failure, preserve Phase 2A state and the
-- unreviewed direct grant so an operator can inspect it.
DO $direct_writer_rollback_assertions$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                 WHERE tgrelid='public.appointments'::regclass
                   AND tgname='phase2a_appointment_write_barrier'
                   AND NOT tgisinternal)
     OR to_regclass('public.customers') IS NOT NULL
     OR EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema='public' AND table_name='appointments'
                  AND column_name IN ('customer_id','price_snapshot')) THEN
    RAISE EXCEPTION 'Custom-role rollback failed: Phase 2A barrier/schema was not restored';
  END IF;
  IF NOT has_table_privilege('phase2b_unreviewed_writer','public.appointments','INSERT,UPDATE') THEN
    RAISE EXCEPTION 'Custom-role rollback failed: unreviewed grant was silently removed';
  END IF;
END;
$direct_writer_rollback_assertions$;