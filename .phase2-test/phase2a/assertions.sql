-- Assertions after the transformed Phase 2A migration succeeds.
SET search_path = pg_catalog, public, extensions;

DO $phase2a_assertions$
DECLARE
  value_count integer;
BEGIN
  IF (SELECT count(*) FROM public.profiles
      WHERE id IN ('a2000000-0000-4000-8000-000000000001',
                   'a2000000-0000-4000-8000-000000000002')
        AND slot_interval_minutes=30) <> 2 THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: existing profiles did not receive interval 30';
  END IF;
  IF (SELECT count(*) FROM public.services WHERE is_active) <> 2 THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: existing services did not default active';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conrelid='public.services'::regclass
                   AND conname='services_duration_minutes_positive')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid='public.appointments'::regclass
                      AND conname='appointments_duration_snapshot_positive')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid='public.appointments'::regclass
                      AND conname='appointments_duration_integrity_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid='public.appointments'::regclass
                      AND conname='appointments_positive_interval_check') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: required duration/interval checks are missing';
  END IF;
  IF (SELECT count(*) FROM public.appointments
      WHERE duration_minutes_snapshot=30
        AND end_time-start_time=interval '30 minutes') <> 2 THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: synthetic duration snapshots are incorrect';
  END IF;
  IF (SELECT count(*) FROM public.appointments WHERE status='no_show') <> 1
     OR (SELECT count(*) FROM public.appointments WHERE status='scheduled') <> 1
     OR EXISTS (SELECT 1 FROM public.appointments WHERE status='noshow') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: only the bound synthetic status was not normalized';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles
             WHERE id='a2000000-0000-4000-8000-000000000003') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: guarded synthetic orphan remains';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='appointments_profile_service_fkey'
                   AND confdeltype='r')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid='public.services'::regclass
                      AND conname='services_profile_id_fkey' AND confdeltype='r')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid='public.appointments'::regclass
                      AND conname='appointments_profile_id_fkey' AND confdeltype='r') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: restrictive tenant/history FKs are missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='appointments_no_overlap' AND contype='x') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: GiST exclusion constraint is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='btree_gist') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: btree_gist is not installed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                 WHERE tgrelid='public.appointments'::regclass
                   AND tgname='phase2a_appointment_write_barrier'
                   AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: appointment write barrier is missing';
  END IF;
  IF has_table_privilege('anon','public.appointments','SELECT')
     OR has_table_privilege('anon','public.appointments','INSERT')
     OR has_table_privilege('authenticated','public.appointments','INSERT')
     OR has_table_privilege('authenticated','public.appointments','UPDATE') THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: appointment grants are broader than the contract';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.appointments'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.profiles'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.services'::regclass) THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: RLS is not enabled on all base tables';
  END IF;
  SELECT count(*) INTO value_count FROM pg_policies
  WHERE schemaname='public' AND tablename IN ('profiles','services','appointments');
  IF value_count <> 7 THEN
    RAISE EXCEPTION 'Phase 2A assertion failed: expected seven explicitly scoped owner policies, got %', value_count;
  END IF;
END;
$phase2a_assertions$;

-- Verify owner scoping via the emulated auth.uid() claim. No client-side filters.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','a2000000-0000-4000-8000-000000000001',true);
DO $owner_scope$
BEGIN
  IF (SELECT count(*) FROM public.profiles) <> 1
     OR EXISTS (SELECT 1 FROM public.profiles
                WHERE id='a2000000-0000-4000-8000-000000000002') THEN
    RAISE EXCEPTION 'Phase 2A RLS assertion failed: owner A profile scope leaked';
  END IF;
  IF (SELECT count(*) FROM public.appointments) <> 2 THEN
    RAISE EXCEPTION 'Phase 2A RLS assertion failed: owner A cannot read own appointments';
  END IF;
  IF (SELECT count(*) FROM public.services) <> 1 THEN
    RAISE EXCEPTION 'Phase 2A RLS assertion failed: owner A service scope is incorrect';
  END IF;
  UPDATE public.services SET price=price+1
  WHERE profile_id='a2000000-0000-4000-8000-000000000002';
  IF FOUND THEN
    RAISE EXCEPTION 'Phase 2A RLS assertion failed: owner A modified owner B service';
  END IF;
END;
$owner_scope$;
ROLLBACK;

-- Anonymous appointment access must fail at privilege enforcement.
BEGIN;
SET LOCAL ROLE anon;
DO $anon_denied$
BEGIN
  BEGIN
    PERFORM 1 FROM public.appointments;
    RAISE EXCEPTION 'Phase 2A RLS assertion failed: anon appointment SELECT unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END;
$anon_denied$;
ROLLBACK;

-- The production proposal's barrier is tested, never disabled. The exclusion
-- constraint behavior is exercised on a separate temporary probe table below.
DO $barrier_assertion$
BEGIN
  BEGIN
    INSERT INTO public.appointments
      (id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,
       status,duration_minutes_snapshot)
    VALUES ('f2a10000-0000-4000-8000-000000000010',
            'a2000000-0000-4000-8000-000000000001',
            'b2000000-0000-4000-8000-000000000001',
            'SYNTHETIC BARRIER CHECK','+999555000010',
            TIMESTAMPTZ '2026-10-02 10:00:00+00',TIMESTAMPTZ '2026-10-02 10:30:00+00',
            'scheduled',30);
    RAISE EXCEPTION 'Phase 2A assertion failed: appointment write unexpectedly succeeded';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    NULL;
  END;
END;
$barrier_assertion$;

-- Isolated constraint probe: tests btree_gist/exclusion behavior without any
-- write to public.appointments or any removal/bypass of its active barrier.
CREATE TEMP TABLE phase2a_overlap_probe (
  business_id uuid NOT NULL,
  start_time timestamptz NOT NULL,
  end_time timestamptz NOT NULL,
  status text NOT NULL
);
ALTER TABLE phase2a_overlap_probe ADD CONSTRAINT phase2a_probe_no_overlap
  EXCLUDE USING gist (
    business_id WITH =,
    tstzrange(start_time,end_time,'[)') WITH &&
  ) WHERE (status <> 'cancelled');
INSERT INTO phase2a_overlap_probe VALUES
  ('a2000000-0000-4000-8000-000000000001',TIMESTAMPTZ '2036-10-02 09:00+00',TIMESTAMPTZ '2036-10-02 09:45+00','scheduled'),
  ('a2000000-0000-4000-8000-000000000001',TIMESTAMPTZ '2036-10-02 09:45+00',TIMESTAMPTZ '2036-10-02 10:30+00','scheduled'),
  ('a2000000-0000-4000-8000-000000000002',TIMESTAMPTZ '2036-10-02 09:00+00',TIMESTAMPTZ '2036-10-02 10:30+00','scheduled'),
  ('a2000000-0000-4000-8000-000000000001',TIMESTAMPTZ '2036-10-02 09:15+00',TIMESTAMPTZ '2036-10-02 09:30+00','cancelled');
DO $overlap_probe_assertion$
DECLARE
  partial_blocked boolean := false;
  contained_blocked boolean := false;
BEGIN
  BEGIN
    INSERT INTO phase2a_overlap_probe VALUES
      ('a2000000-0000-4000-8000-000000000001',TIMESTAMPTZ '2036-10-02 09:30+00',TIMESTAMPTZ '2036-10-02 09:50+00','scheduled');
  EXCEPTION WHEN exclusion_violation THEN partial_blocked := true;
  END;
  BEGIN
    INSERT INTO phase2a_overlap_probe VALUES
      ('a2000000-0000-4000-8000-000000000001',TIMESTAMPTZ '2036-10-02 09:10+00',TIMESTAMPTZ '2036-10-02 09:20+00','scheduled');
  EXCEPTION WHEN exclusion_violation THEN contained_blocked := true;
  END;
  IF NOT partial_blocked OR NOT contained_blocked THEN
    RAISE EXCEPTION 'Phase 2A exclusion probe failed to reject overlapping intervals';
  END IF;
  IF (SELECT count(*) FROM phase2a_overlap_probe
      WHERE business_id='a2000000-0000-4000-8000-000000000001') <> 3 THEN
    RAISE EXCEPTION 'Phase 2A exclusion probe failed cancelled/back-to-back behavior';
  END IF;
END;
$overlap_probe_assertion$;