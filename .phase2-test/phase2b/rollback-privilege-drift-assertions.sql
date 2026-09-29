-- After the expected late Phase 2B failure, prove the full transaction rolled
-- back and the deliberately inherited grant remains for diagnosis.
DO $phase2b_rollback_assertions$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                 WHERE tgrelid='public.appointments'::regclass
                   AND tgname='phase2a_appointment_write_barrier'
                   AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Phase 2B rollback failed: Phase 2A write barrier was not restored';
  END IF;
  IF to_regclass('public.customers') IS NOT NULL
     OR EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema='public' AND table_name='appointments'
                  AND column_name IN ('customer_id','price_snapshot')) THEN
    RAISE EXCEPTION 'Phase 2B rollback failed: customer/snapshot DDL survived';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='appointments_no_overlap' AND contype='x')
     OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_extension WHERE extname='btree_gist')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema='public' AND table_name='appointments'
                      AND column_name='duration_minutes_snapshot')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema='public' AND table_name='profiles'
                      AND column_name='slot_interval_minutes') THEN
    RAISE EXCEPTION 'Phase 2B rollback failed: Phase 2A foundation was not preserved';
  END IF;
  IF to_regrole('booking_api') IS NOT NULL OR to_regrole('booking_executor') IS NOT NULL
     OR to_regnamespace('phase2_private') IS NOT NULL THEN
    RAISE EXCEPTION 'Phase 2B rollback failed: booking roles/schema survived';
  END IF;
  IF NOT pg_has_role('service_role','phase2b_inherited_service_grant','MEMBER')
     OR NOT has_table_privilege('service_role','public.appointments','SELECT,INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'Phase 2B rollback failed: pre-existing inherited role grant was changed';
  END IF;
  IF (SELECT count(*) FROM public.appointments) <> 2
     OR (SELECT count(*) FROM public.appointments WHERE status='no_show') <> 1
     OR (SELECT count(*) FROM public.appointments WHERE status='scheduled') <> 1
     OR EXISTS (SELECT 1 FROM public.appointments WHERE status='noshow') THEN
    RAISE EXCEPTION 'Phase 2B rollback failed: Phase 2A synthetic history changed';
  END IF;
END;
$phase2b_rollback_assertions$;