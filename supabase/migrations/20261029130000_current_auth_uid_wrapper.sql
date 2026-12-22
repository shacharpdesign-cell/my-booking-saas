BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';
SET LOCAL search_path = pg_catalog;

DO $preflight$
BEGIN
  IF current_user <> 'postgres'
     OR pg_catalog.to_regnamespace('public') IS NULL
     OR pg_catalog.to_regnamespace('phase2_private') IS NULL
     OR pg_catalog.to_regprocedure('auth.uid()') IS NULL
     OR pg_catalog.pg_get_function_result(pg_catalog.to_regprocedure('auth.uid()')) <> 'uuid'
     OR pg_catalog.to_regrole('anon') IS NULL
     OR pg_catalog.to_regrole('authenticated') IS NULL
     OR pg_catalog.to_regrole('authenticator') IS NULL
     OR pg_catalog.to_regrole('service_role') IS NULL
     OR pg_catalog.to_regrole('booking_api') IS NULL
     OR pg_catalog.to_regrole('booking_executor') IS NULL THEN
    RAISE EXCEPTION 'Auth UID wrapper migration blocked: expected Auth function, schemas, or roles are missing';
  END IF;

  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_executor'
         AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_api'
         AND rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) THEN
    RAISE EXCEPTION 'Auth UID wrapper migration blocked: booking role attributes differ from the approved boundary';
  END IF;

  IF pg_catalog.has_schema_privilege('booking_executor', 'auth', 'USAGE') THEN
    RAISE EXCEPTION 'Auth UID wrapper migration blocked: booking_executor already has Auth schema access';
  END IF;

  IF pg_catalog.to_regprocedure('phase2_private.current_auth_uid()') IS NOT NULL THEN
    RAISE EXCEPTION 'Auth UID wrapper migration blocked: helper already exists; inspect schema drift';
  END IF;
END;
$preflight$;

CREATE FUNCTION phase2_private.current_auth_uid()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT auth.uid()
$function$;

ALTER FUNCTION phase2_private.current_auth_uid() OWNER TO postgres;
REVOKE ALL ON FUNCTION phase2_private.current_auth_uid()
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.current_auth_uid() TO booking_executor;

DO $verify$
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
     OR NOT pg_catalog.has_function_privilege('booking_executor', v_helper, 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon', v_helper, 'EXECUTE')
     OR pg_catalog.has_function_privilege('authenticated', v_helper, 'EXECUTE')
     OR pg_catalog.has_function_privilege('authenticator', v_helper, 'EXECUTE')
     OR pg_catalog.has_function_privilege('booking_api', v_helper, 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', v_helper, 'EXECUTE')
     OR pg_catalog.has_schema_privilege('booking_executor', 'auth', 'USAGE') THEN
    RAISE EXCEPTION 'Auth UID wrapper migration postflight failed: function trust boundary differs';
  END IF;
END;
$verify$;

COMMIT;
