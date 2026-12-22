-- Synthetic-only owner schedule authorization regression.
-- Executed only by .phase2-test/run-tests.ps1 against disposable PostgreSQL.
BEGIN;

DO $privilege_contract$
BEGIN
  IF NOT (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = 'public.profiles'::regclass)
     OR NOT has_column_privilege('authenticated', 'public.profiles', 'weekly_hours', 'UPDATE')
     OR has_column_privilege('authenticated', 'public.profiles', 'business_type', 'UPDATE')
     OR has_column_privilege('authenticated', 'public.profiles', 'business_status', 'UPDATE')
     OR has_column_privilege('anon', 'public.profiles', 'weekly_hours', 'UPDATE') THEN
    RAISE EXCEPTION 'Weekly-hours authorization boundary is missing or broader than expected';
  END IF;
END;
$privilege_contract$;

SET LOCAL ROLE anon;
DO $before_update_availability$
DECLARE
  v_date date := DATE '2099-01-05';
  v_has_ten boolean;
  v_has_twelve boolean;
BEGIN
  IF extract(dow FROM v_date) <> 1 THEN
    RAISE EXCEPTION 'Weekly-hours test date is not Monday';
  END IF;
  SELECT bool_or(local_label = '10:00'), bool_or(local_label = '12:00')
  INTO v_has_ten, v_has_twelve
  FROM public.public_available_slots(
    'fixture-business-a',
    'b0000000-0000-4000-8000-000000000001',
    v_date
  );
  IF v_has_ten IS DISTINCT FROM true OR v_has_twelve IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Synthetic baseline schedule did not expose expected public availability';
  END IF;
END;
$before_update_availability$;

RESET ROLE;
SET LOCAL request.jwt.claim.sub = 'a0000000-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
DO $owner_schedule_update$
DECLARE
  v_schedule jsonb := '{"1":{"is_open":true,"start":"12:00","end":"13:00"}}'::jsonb;
  v_invalid jsonb;
  v_stored jsonb;
  v_rows bigint;
  v_rejected boolean;
BEGIN
  UPDATE public.profiles
  SET weekly_hours = v_schedule
  WHERE id = 'a0000000-0000-4000-8000-000000000001';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN
    RAISE EXCEPTION 'Authenticated owner could not update their own weekly_hours';
  END IF;

  UPDATE public.profiles
  SET weekly_hours = '{}'::jsonb
  WHERE id = 'a0000000-0000-4000-8000-000000000002';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 0 THEN
    RAISE EXCEPTION 'Owner updated another tenant weekly_hours';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = 'a0000000-0000-4000-8000-000000000002'
  ) THEN
    RAISE EXCEPTION 'Owner can read another tenant profile through RLS';
  END IF;

  FOREACH v_invalid IN ARRAY ARRAY[
    '{"1":{"is_open":true,"start":"17:00","end":"09:00"}}'::jsonb,
    '{"7":{"is_open":false}}'::jsonb,
    '{"1":{"is_open":true,"start":"12:00"}}'::jsonb,
    '{"1":{"is_open":true,"start":"24:00","end":"25:00"}}'::jsonb
  ] LOOP
    v_rejected := false;
    BEGIN
      UPDATE public.profiles
      SET weekly_hours = v_invalid
      WHERE id = 'a0000000-0000-4000-8000-000000000001';
    EXCEPTION WHEN check_violation THEN
      v_rejected := true;
    END;
    IF NOT v_rejected THEN
      RAISE EXCEPTION 'Invalid weekly_hours schedule was accepted: %', v_invalid;
    END IF;
  END LOOP;

  SELECT weekly_hours INTO STRICT v_stored
  FROM public.profiles
  WHERE id = 'a0000000-0000-4000-8000-000000000001';
  IF v_stored IS DISTINCT FROM v_schedule THEN
    RAISE EXCEPTION 'Rejected schedule changed the last valid weekly_hours value';
  END IF;
END;
$owner_schedule_update$;
COMMIT;

BEGIN;
SET LOCAL ROLE anon;
DO $anonymous_write_denied$
DECLARE
  v_denied boolean := false;
  v_rows bigint;
BEGIN
  BEGIN
    UPDATE public.profiles
    SET weekly_hours = '{}'::jsonb
    WHERE id = 'a0000000-0000-4000-8000-000000000001';
    GET DIAGNOSTICS v_rows = ROW_COUNT;
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'Anonymous weekly_hours update was not denied (affected rows: %)', v_rows;
  END IF;
END;
$anonymous_write_denied$;
COMMIT;
