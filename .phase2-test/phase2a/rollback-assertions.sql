-- Run after an expected Phase 2A migration failure. All DDL/data must roll back.
DO $rollback_assertions$
DECLARE
  appointment_count integer;
BEGIN
  SELECT count(*) INTO appointment_count FROM public.appointments;
  IF appointment_count NOT IN (2,3) THEN
    RAISE EXCEPTION 'Rollback assertion failed: expected two baseline appointments and at most one explicit negative-test row, got %', appointment_count;
  END IF;
  IF (SELECT count(*) FROM public.appointments
      WHERE id IN ('f2a10000-0000-4000-8000-000000000001',
                   'f2a10000-0000-4000-8000-000000000002')) <> 2 THEN
    RAISE EXCEPTION 'Rollback assertion failed: synthetic evidence appointments are missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.appointments
             WHERE id='f2a10000-0000-4000-8000-000000000001'
               AND (status<>'noshow'
                 OR start_time<>TIMESTAMPTZ '2026-09-30 09:00:00+00'
                 OR end_time<>TIMESTAMPTZ '2026-09-30 09:30:00+00'))
     OR EXISTS (SELECT 1 FROM public.appointments
                WHERE id='f2a10000-0000-4000-8000-000000000002'
                  AND (status<>'scheduled'
                    OR start_time<>TIMESTAMPTZ '2026-09-30 09:30:00+00'
                    OR end_time<>TIMESTAMPTZ '2026-09-30 10:00:00+00')) THEN
    RAISE EXCEPTION 'Rollback assertion failed: synthetic evidence appointment values changed';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema='public' AND table_name='appointments'
               AND column_name='duration_minutes_snapshot') THEN
    RAISE EXCEPTION 'Rollback assertion failed: snapshot column survived failed transaction';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema='public' AND table_name='profiles'
               AND column_name='slot_interval_minutes') THEN
    RAISE EXCEPTION 'Rollback assertion failed: slot interval column survived failed transaction';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='unique_appointment_slot') THEN
    RAISE EXCEPTION 'Rollback assertion failed: original unique constraint was changed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
             WHERE tgrelid='public.appointments'::regclass
               AND tgname='phase2a_appointment_write_barrier') THEN
    RAISE EXCEPTION 'Rollback assertion failed: Phase 2A barrier exists after failed migration';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.appointments
                 WHERE id='f2a10000-0000-4000-8000-000000000001'
                   AND status='noshow'
                   AND start_time=TIMESTAMPTZ '2026-09-30 09:00:00+00') THEN
    RAISE EXCEPTION 'Rollback assertion failed: synthetic evidence row A was modified';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles
                 WHERE id='a2000000-0000-4000-8000-000000000003') THEN
    RAISE EXCEPTION 'Rollback assertion failed: guarded synthetic profile was deleted';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname='btree_gist') THEN
    RAISE EXCEPTION 'Rollback assertion failed: extension creation survived failed transaction';
  END IF;
END;
$rollback_assertions$;