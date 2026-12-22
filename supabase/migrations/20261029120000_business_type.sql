BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $preflight$
DECLARE
  v_expected_executor_membership boolean;
BEGIN
  IF to_regclass('public.profiles') IS NULL THEN
    RAISE EXCEPTION 'Business type migration blocked: public.profiles is missing';
  END IF;
  IF to_regclass('public.appointments') IS NULL THEN
    RAISE EXCEPTION 'Business type migration blocked: public.appointments is missing';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'profiles'
      AND column_name = 'business_type'
  ) THEN
    RAISE EXCEPTION 'Business type migration blocked: profiles.business_type already exists';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'booking_executor'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'booking_api'
  ) THEN
    RAISE EXCEPTION 'Business type migration blocked: Phase 2B booking roles are missing';
  END IF;
  IF to_regnamespace('phase2_private') IS NULL
     OR to_regprocedure('phase2_private.create_appointment(uuid,uuid,date,time without time zone,text,text,uuid,text)') IS NULL
     OR to_regprocedure('public.booking_create(text,uuid,date,time without time zone,text,text,text)') IS NULL
     OR to_regprocedure('public.owner_create_appointment(uuid,date,time without time zone,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'Business type migration blocked: Phase 2B booking schema is not installed';
  END IF;
  IF NOT has_table_privilege('booking_executor', 'public.profiles', 'SELECT')
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_class c
       WHERE c.oid = 'public.profiles'::regclass
         AND c.relrowsecurity
     )
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_policies p
       WHERE p.schemaname = 'public'
         AND p.tablename = 'profiles'
         AND p.policyname = 'phase2b_profiles_executor_select'
         AND p.cmd = 'SELECT'
         AND p.roles @> ARRAY['booking_executor']::name[]
         AND p.qual = 'true'
     ) THEN
    RAISE EXCEPTION 'Business type migration blocked: booking executor profile-read boundary is missing';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.appointments'::regclass
         AND conname = 'appointments_no_overlap'
         AND contype = 'x'
         AND convalidated
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.appointments'::regclass
         AND conname = 'appointments_duration_integrity_check'
         AND convalidated
     ) THEN
    RAISE EXCEPTION 'Business type migration blocked: Phase 2A booking constraints are missing or unvalidated';
  END IF;
  IF to_regprocedure('public.public_business_type(text)') IS NOT NULL THEN
    RAISE EXCEPTION 'Business type migration blocked: public_business_type(text) already exists';
  END IF;
  IF to_regprocedure('phase2_private.guard_business_type_appointment_write()') IS NOT NULL
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_trigger
       WHERE tgrelid = 'public.appointments'::regclass
         AND tgname = 'appointments_business_type_booking_guard'
         AND NOT tgisinternal
     ) THEN
    RAISE EXCEPTION 'Business type migration blocked: appointment type guard already exists';
  END IF;
  SELECT count(*) = 1 AND COALESCE(bool_or(
    member_role.rolname = 'postgres' AND (
      (grantor_role.rolname = 'postgres'
       AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'postgres' AND rolsuper)
       AND NOT membership.inherit_option AND membership.set_option AND NOT membership.admin_option)
      OR
      (grantor_role.rolname = 'supabase_admin'
       AND NOT membership.inherit_option AND NOT membership.set_option AND membership.admin_option)
    )
  ), false)
  INTO v_expected_executor_membership
  FROM pg_catalog.pg_auth_members AS membership
  JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid = membership.roleid
  JOIN pg_catalog.pg_roles AS member_role ON member_role.oid = membership.member
  JOIN pg_catalog.pg_roles AS grantor_role ON grantor_role.oid = membership.grantor
  WHERE granted_role.rolname = 'booking_executor';

  IF current_user <> 'postgres'
     OR (NOT v_expected_executor_membership AND EXISTS (
       SELECT 1 FROM pg_catalog.pg_auth_members AS membership
       WHERE membership.roleid = pg_catalog.to_regrole('booking_executor')
     ))
     OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR has_schema_privilege('booking_executor', 'phase2_private', 'CREATE')
     THEN
    RAISE EXCEPTION 'Business type migration blocked: executor temporary ownership privileges are not in the expected state';
  END IF;
END;
$preflight$;

GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;

ALTER TABLE public.profiles
  ADD COLUMN business_type text NOT NULL DEFAULT 'barber',
  ADD CONSTRAINT profiles_business_type_check
    CHECK (business_type IN ('barber', 'trainer'));

COMMENT ON COLUMN public.profiles.business_type IS
  'Business module discriminator; validated by profiles_business_type_check.';

GRANT SELECT (business_type) ON public.profiles TO booking_executor;
GRANT INSERT (business_type) ON public.profiles TO authenticated;

CREATE FUNCTION public.public_business_type(p_slug text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT p.business_type
  FROM public.profiles AS p
  WHERE p.slug = p_slug
$function$;

ALTER FUNCTION public.public_business_type(text) OWNER TO booking_executor;

CREATE FUNCTION phase2_private.guard_business_type_appointment_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    WHERE p.id = NEW.profile_id
      AND p.business_type = 'barber'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Appointment booking is not enabled for this business type';
  END IF;
  RETURN NEW;
END;
$function$;

ALTER FUNCTION phase2_private.guard_business_type_appointment_write()
  OWNER TO booking_executor;

CREATE TRIGGER appointments_business_type_booking_guard
BEFORE INSERT OR UPDATE OF profile_id, start_time, end_time
ON public.appointments
FOR EACH ROW
EXECUTE FUNCTION phase2_private.guard_business_type_appointment_write();

REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;
SET ROLE booking_executor;
REVOKE ALL ON FUNCTION public.public_business_type(text)
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.public_business_type(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION phase2_private.guard_business_type_appointment_write()
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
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
         AND NOT (member_role.rolname = 'postgres'
           AND grantor_role.rolname = 'supabase_admin'
           AND NOT membership.inherit_option
           AND NOT membership.set_option
           AND membership.admin_option)
     ) OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR has_schema_privilege('booking_executor', 'phase2_private', 'CREATE') THEN
    RAISE EXCEPTION 'Business type migration verification failed: temporary executor privileges remain';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.public_business_type(text)'::regprocedure
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'phase2_private.guard_business_type_appointment_write()'::regprocedure
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) THEN
    RAISE EXCEPTION 'Business type migration verification failed: trusted function boundary is incorrect';
  END IF;
  IF NOT has_column_privilege('authenticated', 'public.profiles', 'business_type', 'INSERT')
     OR has_column_privilege('authenticated', 'public.profiles', 'business_type', 'UPDATE')
     OR NOT has_function_privilege('anon', 'public.public_business_type(text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.public_business_type(text)', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.public_business_type(text)', 'EXECUTE')
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_trigger
       WHERE tgrelid = 'public.appointments'::regclass
         AND tgname = 'appointments_business_type_booking_guard'
         AND NOT tgisinternal
         AND tgenabled = 'O'
     ) THEN
    RAISE EXCEPTION 'Business type migration verification failed';
  END IF;
END;
$verify$;

COMMIT;