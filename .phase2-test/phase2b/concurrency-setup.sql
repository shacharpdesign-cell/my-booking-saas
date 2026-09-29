-- Test coordinator only. It does not alter booking tables or bypass constraints.
CREATE SCHEMA IF NOT EXISTS phase2_test;
CREATE TABLE phase2_test.concurrency_gate (
  case_key text PRIMARY KEY,
  expected_workers integer NOT NULL CHECK (expected_workers = 2),
  released boolean NOT NULL DEFAULT false
);

CREATE OR REPLACE FUNCTION phase2_test.wait_for_release(p_case_key text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, phase2_test
AS $function$
DECLARE
  opened boolean;
  started_at timestamptz := clock_timestamp();
BEGIN
  LOOP
    SELECT released INTO opened FROM phase2_test.concurrency_gate
    WHERE case_key = p_case_key;
    IF opened THEN RETURN; END IF;
    IF clock_timestamp() - started_at > interval '30 seconds' THEN
      RAISE EXCEPTION 'Concurrency gate timed out waiting for independent session release';
    END IF;
    PERFORM pg_sleep(0.01);
  END LOOP;
END;
$function$;

GRANT USAGE ON SCHEMA phase2_test TO postgres, phase2_test, booking_api, authenticated;
GRANT EXECUTE ON FUNCTION phase2_test.wait_for_release(text) TO booking_api, authenticated;