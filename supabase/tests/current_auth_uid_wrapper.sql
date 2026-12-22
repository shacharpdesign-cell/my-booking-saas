DO $auth_uid_wrapper_contract$
DECLARE
  v_helper oid := pg_catalog.to_regprocedure('phase2_private.current_auth_uid()');
BEGIN
  IF v_helper IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc AS helper
       WHERE helper.oid = v_helper
         AND helper.proowner = 'postgres'::regrole
         AND helper.prosecdef
         AND helper.provolatile = 's'
         AND helper.proconfig @> ARRAY['search_path=pg_catalog']
         AND pg_catalog.btrim(helper.prosrc, E' \t\n\r') = 'SELECT auth.uid()'
     )
     OR NOT has_function_privilege('booking_executor', v_helper, 'EXECUTE')
     OR has_function_privilege('anon', v_helper, 'EXECUTE')
     OR has_function_privilege('authenticated', v_helper, 'EXECUTE')
     OR has_function_privilege('authenticator', v_helper, 'EXECUTE')
     OR has_function_privilege('booking_api', v_helper, 'EXECUTE')
     OR has_function_privilege('service_role', v_helper, 'EXECUTE')
     OR has_schema_privilege('booking_executor', 'auth', 'USAGE') THEN
    RAISE EXCEPTION 'Auth UID wrapper contract or execution boundary is invalid';
  END IF;
END;
$auth_uid_wrapper_contract$;

BEGIN;
SET LOCAL ROLE booking_executor;
DO $unauthenticated_subject$
BEGIN
  IF phase2_private.current_auth_uid() IS NOT NULL THEN
    RAISE EXCEPTION 'Auth UID wrapper returned a subject without an authenticated JWT claim';
  END IF;
END;
$unauthenticated_subject$;
ROLLBACK;

BEGIN;
SET LOCAL request.jwt.claim.sub = 'd1000000-0000-4000-8000-000000000001';
SET LOCAL ROLE booking_executor;
DO $authenticated_subject$
BEGIN
  IF phase2_private.current_auth_uid()
       IS DISTINCT FROM 'd1000000-0000-4000-8000-000000000001'::uuid THEN
    RAISE EXCEPTION 'Auth UID wrapper did not propagate the verified JWT subject';
  END IF;
END;
$authenticated_subject$;
ROLLBACK;

SELECT 'PASS Auth UID wrapper ownership, SECURITY DEFINER, search_path, restricted EXECUTE, unauthenticated NULL, and synthetic JWT subject propagation' AS result;
