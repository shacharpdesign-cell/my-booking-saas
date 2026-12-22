-- Independent-connection persistence and public availability regression.
-- Executed only by .phase2-test/run-tests.ps1 against disposable PostgreSQL.
DO $persisted_availability$
DECLARE
  v_schedule jsonb;
BEGIN
  SELECT weekly_hours INTO STRICT v_schedule
  FROM public.profiles
  WHERE id = 'a0000000-0000-4000-8000-000000000001';
  IF v_schedule IS DISTINCT FROM '{"1":{"is_open":true,"start":"12:00","end":"13:00"}}'::jsonb THEN
    RAISE EXCEPTION 'Owner weekly_hours update did not persist across database connections';
  END IF;
END;
$persisted_availability$;

BEGIN;
SET LOCAL ROLE anon;
DO $public_availability$
DECLARE
  v_opening_labels text[];
  v_closed_day_count bigint;
BEGIN
  SELECT array_agg(local_label ORDER BY start_at)
  INTO v_opening_labels
  FROM public.public_available_slots(
    'fixture-business-a',
    'b0000000-0000-4000-8000-000000000001',
    DATE '2099-01-05'
  );
  IF v_opening_labels IS DISTINCT FROM ARRAY['12:00','12:15','12:30']::text[] THEN
    RAISE EXCEPTION 'Updated schedule did not constrain public booking availability: %',
      v_opening_labels;
  END IF;

  SELECT count(*) INTO v_closed_day_count
  FROM public.public_available_slots(
    'fixture-business-a',
    'b0000000-0000-4000-8000-000000000001',
    DATE '2099-01-06'
  );
  IF v_closed_day_count <> 0 THEN
    RAISE EXCEPTION 'A day omitted from weekly_hours unexpectedly exposed public slots';
  END IF;
END;
$public_availability$;
COMMIT;

UPDATE public.profiles
SET weekly_hours = '{
  "0":{"is_open":true,"start":"08:00","end":"20:00"},
  "1":{"is_open":true,"start":"08:00","end":"20:00"},
  "2":{"is_open":true,"start":"08:00","end":"20:00"},
  "3":{"is_open":true,"start":"08:00","end":"20:00"},
  "4":{"is_open":true,"start":"08:00","end":"20:00"},
  "5":{"is_open":true,"start":"08:00","end":"13:00"},
  "6":{"is_open":true,"start":"08:00","end":"13:00"}
}'::jsonb
WHERE id = 'a0000000-0000-4000-8000-000000000001';

DO $restore_synthetic_baseline$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = 'a0000000-0000-4000-8000-000000000001'
      AND weekly_hours = '{
        "0":{"is_open":true,"start":"08:00","end":"20:00"},
        "1":{"is_open":true,"start":"08:00","end":"20:00"},
        "2":{"is_open":true,"start":"08:00","end":"20:00"},
        "3":{"is_open":true,"start":"08:00","end":"20:00"},
        "4":{"is_open":true,"start":"08:00","end":"20:00"},
        "5":{"is_open":true,"start":"08:00","end":"13:00"},
        "6":{"is_open":true,"start":"08:00","end":"13:00"}
      }'::jsonb
  ) THEN
    RAISE EXCEPTION 'Weekly-hours test did not restore the synthetic baseline schedule';
  END IF;
END;
$restore_synthetic_baseline$;
