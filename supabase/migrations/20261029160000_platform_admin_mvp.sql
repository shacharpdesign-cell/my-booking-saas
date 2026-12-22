BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
SET LOCAL search_path = pg_catalog;

DO $preflight$
DECLARE
  v_expected_executor_membership boolean;
BEGIN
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
     OR has_schema_privilege('booking_executor', 'phase2_private', 'CREATE') THEN
    RAISE EXCEPTION 'Platform admin migration blocked: unexpected migration/executor privilege state';
  END IF;
  IF to_regclass('public.profiles') IS NULL
     OR to_regclass('public.appointments') IS NULL
     OR to_regnamespace('phase2_private') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL
     OR to_regprocedure('phase2_private.current_auth_uid()') IS NULL
     OR to_regprocedure('public.public_business_type(text)') IS NULL
     OR to_regprocedure('phase2_private.guard_business_type_appointment_write()') IS NULL
     OR to_regprocedure('public.public_business_is_active(text)') IS NOT NULL
     OR to_regclass('phase2_private.platform_admins') IS NOT NULL
     OR to_regclass('phase2_private.platform_admin_audit_log') IS NOT NULL THEN
    RAISE EXCEPTION 'Platform admin migration blocked: expected Phase 2B/business-type schema is missing or admin objects already exist';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_executor' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_api' AND rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) THEN
    RAISE EXCEPTION 'Platform admin migration blocked: booking roles have unexpected attributes';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'profiles'
         AND column_name = 'business_type' AND data_type = 'text'
     ) OR EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'profiles'
         AND column_name = 'business_status'
     ) THEN
    RAISE EXCEPTION 'Platform admin migration blocked: business-type schema is missing or already changed';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.profiles'::regclass
         AND conname = 'profiles_business_type_check' AND contype = 'c' AND convalidated
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.appointments'::regclass
         AND conname = 'appointments_no_overlap' AND contype = 'x' AND convalidated
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.appointments'::regclass
         AND conname = 'appointments_duration_integrity_check' AND convalidated
     ) THEN
    RAISE EXCEPTION 'Platform admin migration blocked: business type or booking constraints are missing';
  END IF;
  IF pg_catalog.pg_get_function_result('public.public_booking_catalog(text)'::regprocedure)
       <> 'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text, cancellation_notice_hours integer)'
     OR pg_catalog.pg_get_function_result('public.public_available_slots(text,uuid,date)'::regprocedure)
       <> 'TABLE(start_at timestamp with time zone, local_label text)' THEN
    RAISE EXCEPTION 'Platform admin migration blocked: existing public booking RPC contracts differ';
  END IF;
  IF NOT has_table_privilege('booking_executor', 'public.profiles', 'SELECT')
     OR NOT has_table_privilege('booking_executor', 'public.services', 'SELECT')
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class
       WHERE oid = 'public.profiles'::regclass AND relrowsecurity
     ) THEN
    RAISE EXCEPTION 'Platform admin migration blocked: executor read boundary or profile RLS is missing';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_policies
       WHERE schemaname = 'public' AND tablename = 'profiles'
         AND policyname = 'phase2b_profiles_executor_select'
         AND cmd = 'SELECT' AND roles @> ARRAY['booking_executor']::name[]
     ) THEN
    RAISE EXCEPTION 'Platform admin migration blocked: executor profile policy is missing';
  END IF;
  IF has_table_privilege('authenticated', 'public.profiles', 'INSERT,UPDATE') THEN
    RAISE EXCEPTION 'Platform admin migration blocked: direct profile table writes exceed the verified column-scoped grant model';
  END IF;
END;
$preflight$;

REVOKE INSERT, UPDATE ON TABLE public.profiles FROM service_role;
DO $service_role_profile_columns$
DECLARE
  columns_sql text;
BEGIN
  SELECT string_agg(format('%I', attribute.attname), ', ' ORDER BY attribute.attnum)
  INTO columns_sql
  FROM pg_catalog.pg_attribute AS attribute
  WHERE attribute.attrelid = 'public.profiles'::regclass
    AND attribute.attnum > 0
    AND NOT attribute.attisdropped;
  IF columns_sql IS NULL THEN
    RAISE EXCEPTION 'Platform admin migration blocked: profile columns could not be enumerated';
  END IF;
  EXECUTE format(
    'REVOKE INSERT (%1$s), UPDATE (%1$s) ON TABLE public.profiles FROM service_role',
    columns_sql
  );
END;
$service_role_profile_columns$;

GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;

ALTER TABLE public.profiles
  ADD COLUMN business_status text NOT NULL DEFAULT 'active',
  ADD CONSTRAINT profiles_business_status_check
    CHECK (business_status IN ('active', 'suspended'));
ALTER TABLE public.profiles
  ALTER COLUMN business_status SET DEFAULT 'suspended';

COMMENT ON COLUMN public.profiles.business_status IS
  'Platform-controlled booking availability; existing businesses are backfilled active, new profiles default suspended.';

CREATE TABLE phase2_private.platform_admins (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL
);

CREATE TABLE phase2_private.platform_admin_audit_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  action text NOT NULL CHECK (action IN ('business_created', 'business_activated', 'business_suspended')),
  target_profile_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  target_owner_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);
CREATE INDEX platform_admin_audit_log_created_idx
  ON phase2_private.platform_admin_audit_log (created_at DESC);

ALTER TABLE phase2_private.platform_admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE phase2_private.platform_admin_audit_log ENABLE ROW LEVEL SECURITY;

CREATE POLICY phase2c_platform_admins_executor_select
  ON phase2_private.platform_admins
  FOR SELECT TO booking_executor USING (true);
CREATE POLICY phase2c_platform_admin_audit_executor_select
  ON phase2_private.platform_admin_audit_log
  FOR SELECT TO booking_executor USING (true);
CREATE POLICY phase2c_platform_admin_audit_executor_insert
  ON phase2_private.platform_admin_audit_log
  FOR INSERT TO booking_executor
  WITH CHECK (EXISTS (
    SELECT 1 FROM phase2_private.platform_admins AS admin
    WHERE admin.user_id = (SELECT auth.uid())
  ));

REVOKE ALL ON TABLE phase2_private.platform_admins
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON TABLE phase2_private.platform_admin_audit_log
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT SELECT ON TABLE phase2_private.platform_admins TO booking_executor;
GRANT SELECT, INSERT ON TABLE phase2_private.platform_admin_audit_log TO booking_executor;

CREATE POLICY phase2c_profiles_admin_executor_insert
  ON public.profiles FOR INSERT TO booking_executor
  WITH CHECK (EXISTS (
    SELECT 1 FROM phase2_private.platform_admins AS admin
    WHERE admin.user_id = (SELECT auth.uid())
  ));
CREATE POLICY phase2c_profiles_admin_executor_update
  ON public.profiles FOR UPDATE TO booking_executor
  USING (EXISTS (
    SELECT 1 FROM phase2_private.platform_admins AS admin
    WHERE admin.user_id = (SELECT auth.uid())
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM phase2_private.platform_admins AS admin
    WHERE admin.user_id = (SELECT auth.uid())
  ));

GRANT INSERT (id, business_name, slug, weekly_hours, business_type, business_status)
  ON public.profiles TO booking_executor;
GRANT UPDATE (business_status) ON public.profiles TO booking_executor;

CREATE FUNCTION phase2_private.is_platform_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT phase2_private.current_auth_uid() IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM phase2_private.platform_admins AS admin
       WHERE admin.user_id = phase2_private.current_auth_uid()
     )
$function$;

CREATE FUNCTION public.platform_admin_check()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT phase2_private.is_platform_admin()
$function$;

CREATE FUNCTION public.platform_admin_list_businesses(
  p_limit integer DEFAULT 100,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  id uuid,
  business_name text,
  slug text,
  business_type text,
  business_status text,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Platform administrator access required';
  END IF;
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200
     OR p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid business list pagination';
  END IF;

  RETURN QUERY
  SELECT p.id, p.business_name, p.slug, p.business_type, p.business_status, p.created_at
  FROM public.profiles AS p
  ORDER BY p.created_at DESC, p.id
  LIMIT p_limit OFFSET p_offset;
END;
$function$;

CREATE FUNCTION public.platform_admin_create_business(
  p_owner_id uuid,
  p_business_name text,
  p_slug text,
  p_business_type text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_name text := pg_catalog.btrim(p_business_name);
  v_slug text := pg_catalog.lower(pg_catalog.btrim(p_slug));
  v_existing_name text;
  v_existing_slug text;
  v_existing_type text;
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Platform administrator access required';
  END IF;
  IF p_owner_id IS NULL
     OR v_name IS NULL OR pg_catalog.length(v_name) < 2 OR pg_catalog.length(v_name) > 120
     OR v_slug IS NULL OR pg_catalog.length(v_slug) > 63
     OR v_slug !~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'
     OR p_business_type IS NULL OR p_business_type NOT IN ('barber', 'trainer') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid business details';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_owner_id::text, 0)
  );
  SELECT p.business_name, p.slug, p.business_type
  INTO v_existing_name, v_existing_slug, v_existing_type
  FROM public.profiles AS p
  WHERE p.id = p_owner_id
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_name = v_name AND v_existing_slug = v_slug
       AND v_existing_type = p_business_type THEN
      RETURN p_owner_id;
    END IF;
    RAISE EXCEPTION USING ERRCODE = '23505',
      MESSAGE = 'Owner already has a different business profile';
  END IF;

  INSERT INTO public.profiles (
    id, business_name, slug, weekly_hours, business_type, business_status
  ) VALUES (
    p_owner_id, v_name, v_slug, '{}'::jsonb, p_business_type, 'suspended'
  ) RETURNING id INTO v_profile_id;

  INSERT INTO phase2_private.platform_admin_audit_log
    (actor_user_id, action, target_profile_id, target_owner_id)
  VALUES (phase2_private.current_auth_uid(), 'business_created', v_profile_id, p_owner_id);
  RETURN v_profile_id;
END;
$function$;

CREATE FUNCTION public.platform_admin_set_business_status(
  p_profile_id uuid,
  p_business_status text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_owner_id uuid;
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Platform administrator access required';
  END IF;
  IF p_profile_id IS NULL OR p_business_status IS NULL
     OR p_business_status NOT IN ('active', 'suspended') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid business status';
  END IF;

  UPDATE public.profiles
  SET business_status = p_business_status
  WHERE id = p_profile_id
  RETURNING id INTO v_owner_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Business not found';
  END IF;

  INSERT INTO phase2_private.platform_admin_audit_log
    (actor_user_id, action, target_profile_id, target_owner_id)
  VALUES (
    phase2_private.current_auth_uid(),
    CASE p_business_status
      WHEN 'active' THEN 'business_activated'
      ELSE 'business_suspended'
    END,
    p_profile_id,
    v_owner_id
  );
  RETURN true;
END;
$function$;

CREATE FUNCTION public.public_business_is_active(p_slug text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT COALESCE((
    SELECT p.business_status = 'active'
    FROM public.profiles AS p
    WHERE p.slug = p_slug
  ), false)
$function$;

CREATE FUNCTION phase2_private.guard_business_status_booking_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles AS p
    WHERE p.id = NEW.profile_id AND p.business_status = 'active'
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '23514',
      MESSAGE = 'Booking is not enabled for this business';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER appointments_business_status_booking_guard
BEFORE INSERT OR UPDATE OF profile_id, start_time, end_time
ON public.appointments
FOR EACH ROW
EXECUTE FUNCTION phase2_private.guard_business_status_booking_write();

SET ROLE booking_executor;
CREATE OR REPLACE FUNCTION public.public_booking_catalog(p_slug text)
RETURNS TABLE(
  business_name text, address text, gallery_urls text[], service_id uuid,
  service_name text, duration_minutes integer, price numeric,
  city text, customer_information text, cancellation_notice_hours integer
)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug) = '' THEN RETURN; END IF;
  RETURN QUERY
  SELECT p.business_name, p.address, p.gallery_urls,
         s.id, s.name, s.duration_minutes, s.price,
         p.city, p.customer_information, p.cancellation_notice_hours
  FROM public.profiles AS p
  JOIN public.services AS s ON s.profile_id = p.id AND s.is_active
  WHERE p.slug = p_slug AND p.business_status = 'active'
  ORDER BY s.name, s.id;
EXCEPTION WHEN OTHERS THEN RETURN;
END;
$function$;

CREATE OR REPLACE FUNCTION public.public_available_slots(
  p_slug text,
  p_service_id uuid,
  p_local_date date
)
RETURNS TABLE(start_at timestamptz, local_label text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_duration integer;
  v_active boolean;
  v_window record;
  v_local_candidate timestamp without time zone;
  v_resolution_count bigint;
  v_candidate_instant timestamptz;
  v_check record;
BEGIN
  IF p_slug IS NULL OR p_service_id IS NULL OR p_local_date IS NULL THEN RETURN; END IF;
  IF p_local_date < (pg_catalog.clock_timestamp() AT TIME ZONE 'Asia/Jerusalem')::date THEN RETURN; END IF;

  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.slug = p_slug AND p.business_status = 'active';
  IF NOT FOUND THEN RETURN; END IF;

  SELECT s.duration_minutes, s.is_active INTO v_duration, v_active
  FROM public.services AS s
  WHERE s.id = p_service_id AND s.profile_id = v_profile_id;
  IF NOT FOUND OR NOT v_active OR v_duration IS NULL OR v_duration <= 0 THEN RETURN; END IF;

  SELECT * INTO v_window
  FROM phase2_private.resolve_opening_window(v_profile_id, p_local_date);
  IF v_window.result_code <> 'OK' THEN RETURN; END IF;

  v_local_candidate := v_window.opening_local;
  WHILE v_local_candidate < v_window.closing_local LOOP
    SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
    INTO v_resolution_count, v_candidate_instant
    FROM phase2_private.resolve_jerusalem_label(v_local_candidate) AS r;
    IF v_resolution_count = 1 THEN
      SELECT * INTO v_check
      FROM phase2_private.validate_slot(v_profile_id, p_service_id, v_candidate_instant, NULL);
      IF v_check.result_code = 'OK' THEN
        RETURN QUERY SELECT v_candidate_instant,
          pg_catalog.to_char(v_local_candidate, 'HH24:MI');
      END IF;
    END IF;
    v_local_candidate := v_local_candidate
      + pg_catalog.make_interval(mins => v_window.slot_interval);
  END LOOP;
  RETURN;
EXCEPTION WHEN OTHERS THEN
  RETURN;
END;
$function$;
RESET ROLE;

ALTER FUNCTION phase2_private.is_platform_admin() OWNER TO booking_executor;
ALTER FUNCTION public.platform_admin_check() OWNER TO booking_executor;
ALTER FUNCTION public.platform_admin_list_businesses(integer, integer) OWNER TO booking_executor;
ALTER FUNCTION public.platform_admin_create_business(uuid, text, text, text) OWNER TO booking_executor;
ALTER FUNCTION public.platform_admin_set_business_status(uuid, text) OWNER TO booking_executor;
ALTER FUNCTION public.public_business_is_active(text) OWNER TO booking_executor;
ALTER FUNCTION phase2_private.guard_business_status_booking_write() OWNER TO booking_executor;
ALTER FUNCTION public.public_booking_catalog(text) OWNER TO booking_executor;
ALTER FUNCTION public.public_available_slots(text, uuid, date) OWNER TO booking_executor;

REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;
SET ROLE booking_executor;
REVOKE ALL ON FUNCTION phase2_private.is_platform_admin()
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.platform_admin_check()
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.platform_admin_list_businesses(integer, integer)
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.platform_admin_create_business(uuid, text, text, text)
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.platform_admin_set_business_status(uuid, text)
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.public_business_is_active(text)
  FROM PUBLIC, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.guard_business_status_booking_write()
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.public_booking_catalog(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.public_available_slots(text, uuid, date)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.is_platform_admin() TO booking_executor;
GRANT EXECUTE ON FUNCTION public.platform_admin_check() TO authenticated;
GRANT EXECUTE ON FUNCTION public.platform_admin_list_businesses(integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.platform_admin_create_business(uuid, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.platform_admin_set_business_status(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.public_business_is_active(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.public_booking_catalog(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.public_available_slots(text, uuid, date) TO anon, authenticated;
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
    RAISE EXCEPTION 'Platform admin migration left temporary executor privileges';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.platform_admin_create_business(uuid,text,text,text)'::regprocedure
         AND p.proowner = 'booking_executor'::regrole AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.platform_admin_set_business_status(uuid,text)'::regprocedure
         AND p.proowner = 'booking_executor'::regrole AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) THEN
    RAISE EXCEPTION 'Platform admin mutation functions have unexpected owners or settings';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.platform_admin_check()', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.platform_admin_list_businesses(integer,integer)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.platform_admin_set_business_status(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.platform_admin_list_businesses(integer,integer)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Platform admin function grants are broader or narrower than expected';
  END IF;
  IF has_table_privilege('authenticated', 'phase2_private.platform_admins', 'SELECT,INSERT,UPDATE,DELETE')
     OR has_table_privilege('anon', 'phase2_private.platform_admins', 'SELECT,INSERT,UPDATE,DELETE')
     OR has_table_privilege('service_role', 'phase2_private.platform_admins', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_table_privilege('authenticated', 'phase2_private.platform_admin_audit_log', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_table_privilege('authenticated', 'public.profiles', 'INSERT,UPDATE')
      OR has_column_privilege('authenticated', 'public.profiles', 'business_status', 'INSERT')
      OR has_column_privilege('authenticated', 'public.profiles', 'business_status', 'UPDATE')
      OR has_table_privilege('service_role', 'public.profiles', 'INSERT,UPDATE') THEN
    RAISE EXCEPTION 'Platform admin metadata is directly accessible to an application role';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;