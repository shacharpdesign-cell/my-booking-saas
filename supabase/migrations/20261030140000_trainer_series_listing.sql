BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
SET LOCAL search_path = pg_catalog;

DO $preflight$
BEGIN
  IF current_user <> 'postgres'
     OR to_regclass('public.profiles') IS NULL
     OR to_regclass('public.trainer_series') IS NULL
     OR to_regclass('public.trainer_sessions') IS NULL
     OR to_regclass('public.services') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL
     OR to_regprocedure('phase2_private.current_auth_uid()') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_executor' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     )
     OR to_regprocedure('public.trainer_owner_list_series()') IS NOT NULL
     OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR has_schema_privilege('booking_executor', 'phase2_private', 'CREATE')
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_auth_members AS membership
       JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid = membership.roleid
       JOIN pg_catalog.pg_roles AS member_role ON member_role.oid = membership.member
       JOIN pg_catalog.pg_roles AS grantor_role ON grantor_role.oid = membership.grantor
       WHERE granted_role.rolname = 'booking_executor'
         AND NOT (
           member_role.rolname = 'postgres'
           AND grantor_role.rolname = 'supabase_admin'
           AND NOT membership.inherit_option
           AND NOT membership.set_option
           AND membership.admin_option
         )
     ) THEN
    RAISE EXCEPTION 'Trainer series listing migration blocked: dependencies or executor privilege state differ';
  END IF;
END;
$preflight$;

GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public TO booking_executor;

CREATE FUNCTION public.trainer_owner_list_series()
RETURNS TABLE(
  series_id uuid,
  service_id uuid,
  service_name text,
  weekday smallint,
  starts_on date,
  ends_on date,
  local_start time without time zone,
  session_mode text,
  capacity integer,
  series_status text,
  materialized_sessions integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  RETURN QUERY
  SELECT series.id, series.service_id, service.name, series.weekday,
         series.starts_on, series.ends_on, series.local_start,
         series.session_mode, series.capacity, series.series_status,
         (SELECT count(*)::integer
          FROM public.trainer_sessions AS session
          WHERE session.profile_id = v_profile_id
            AND session.series_id = series.id)
  FROM public.trainer_series AS series
  JOIN public.services AS service
    ON service.id = series.service_id AND service.profile_id = series.profile_id
  WHERE series.profile_id = v_profile_id
  ORDER BY series.created_at DESC, series.id;
END;
$function$;

ALTER FUNCTION public.trainer_owner_list_series() OWNER TO booking_executor;
REVOKE CREATE ON SCHEMA public FROM booking_executor;

SET ROLE booking_executor;
REVOKE ALL ON FUNCTION public.trainer_owner_list_series()
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.trainer_owner_list_series() TO authenticated;
RESET ROLE;
REVOKE booking_executor FROM postgres GRANTED BY postgres;

DO $verify$
BEGIN
  IF EXISTS (
       SELECT 1
       FROM pg_catalog.pg_auth_members AS membership
       JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid = membership.roleid
       JOIN pg_catalog.pg_roles AS member_role ON member_role.oid = membership.member
       JOIN pg_catalog.pg_roles AS grantor_role ON grantor_role.oid = membership.grantor
       WHERE granted_role.rolname = 'booking_executor'
         AND NOT (
           member_role.rolname = 'postgres'
           AND grantor_role.rolname = 'supabase_admin'
           AND NOT membership.inherit_option
           AND NOT membership.set_option
           AND membership.admin_option
         )
     ) OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR has_schema_privilege('booking_executor', 'phase2_private', 'CREATE') THEN
    RAISE EXCEPTION 'Trainer series listing migration left temporary executor privileges';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc AS procedure
       WHERE procedure.oid = 'public.trainer_owner_list_series()'::regprocedure
         AND procedure.proowner = 'booking_executor'::regrole
         AND procedure.prosecdef
         AND procedure.proconfig @> ARRAY['search_path=pg_catalog']
     ) THEN
    RAISE EXCEPTION 'Trainer series listing RPC grants or security attributes are unexpected';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;