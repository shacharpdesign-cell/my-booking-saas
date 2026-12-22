BEGIN;

-- Forward-only product type expansion. Keep the existing trainer session tables
-- intact and preserve individual-mode rows for compatibility, but the app UI
-- exposes group fitness only.

ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_business_type_check;

ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_business_type_check
  CHECK (business_type IN ('barber', 'beauty', 'trainer'));

DO $temporary_postgres_membership$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_auth_members AS membership
    JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid = membership.roleid
    JOIN pg_catalog.pg_roles AS member_role ON member_role.oid = membership.member
    WHERE granted_role.rolname = 'booking_executor'
      AND member_role.rolname = 'postgres'
  ) THEN
    PERFORM pg_catalog.set_config('phase2.migration_added_postgres_membership', 'true', true);
  ELSE
    PERFORM pg_catalog.set_config('phase2.migration_added_postgres_membership', 'false', true);
  END IF;
END;
$temporary_postgres_membership$;

DO $temporary_postgres_grant$
BEGIN
  IF pg_catalog.current_setting('phase2.migration_added_postgres_membership', true) = 'true' THEN
    EXECUTE 'GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres';
  END IF;
END;
$temporary_postgres_grant$;
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;
SET ROLE booking_executor;

CREATE OR REPLACE FUNCTION phase2_private.guard_business_type_appointment_write()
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
      AND p.business_type IN ('barber', 'beauty')
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Appointment booking is not enabled for this business type';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.platform_admin_create_business(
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
     OR p_business_type IS NULL OR p_business_type NOT IN ('barber', 'beauty', 'trainer') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid business details';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_owner_id::text, 0));
  SELECT p.business_name, p.slug, p.business_type
  INTO v_existing_name, v_existing_slug, v_existing_type
  FROM public.profiles AS p
  WHERE p.id = p_owner_id
  FOR UPDATE;
  IF FOUND THEN
    IF v_existing_name = v_name AND v_existing_slug = v_slug AND v_existing_type = p_business_type THEN
      RETURN p_owner_id;
    END IF;
    RAISE EXCEPTION USING ERRCODE = '23505', MESSAGE = 'Owner already has a different business profile';
  END IF;

  INSERT INTO public.profiles (id, business_name, slug, weekly_hours, business_type, business_status)
  VALUES (p_owner_id, v_name, v_slug, '{}'::jsonb, p_business_type, 'suspended')
  RETURNING id INTO v_profile_id;

  INSERT INTO phase2_private.platform_admin_audit_log
    (actor_user_id, action, target_profile_id, target_owner_id)
  VALUES (phase2_private.current_auth_uid(), 'business_created', v_profile_id, p_owner_id);

  RETURN v_profile_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trainer_customer_registration_details(p_token_hash text)
RETURNS TABLE(session_id uuid, session_date date, local_start time without time zone, service_name text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_registration public.trainer_registrations%ROWTYPE;
  v_token phase2_private.trainer_registration_tokens%ROWTYPE;
BEGIN
  IF p_token_hash IS NULL THEN RETURN; END IF;
  SELECT t.* INTO v_token
  FROM phase2_private.trainer_registration_tokens AS t
  WHERE t.token_hash = p_token_hash;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT r.* INTO v_registration
  FROM public.trainer_registrations AS r
  WHERE r.id = v_token.registration_id
    AND r.status = 'reserved';
  IF NOT FOUND THEN RETURN; END IF;

  RETURN QUERY
  SELECT s.id, s.session_date, s.local_start, sv.name
  FROM public.trainer_sessions AS s
  JOIN public.services AS sv ON sv.profile_id = s.profile_id AND sv.id = s.service_id
  WHERE s.profile_id = v_registration.profile_id
    AND s.id = v_registration.session_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trainer_customer_reschedule_alternatives(p_token_hash text)
RETURNS TABLE(session_id uuid, session_date date, local_start time without time zone, service_name text, available_seats integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_registration public.trainer_registrations%ROWTYPE;
  v_token phase2_private.trainer_registration_tokens%ROWTYPE;
  v_current public.trainer_sessions%ROWTYPE;
BEGIN
  IF p_token_hash IS NULL THEN RETURN; END IF;
  SELECT t.* INTO v_token
  FROM phase2_private.trainer_registration_tokens AS t
  WHERE t.token_hash = p_token_hash;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT r.* INTO v_registration
  FROM public.trainer_registrations AS r
  WHERE r.id = v_token.registration_id AND r.status = 'reserved';
  IF NOT FOUND THEN RETURN; END IF;
  SELECT s.* INTO v_current
  FROM public.trainer_sessions AS s
  WHERE s.id = v_registration.session_id;

  RETURN QUERY
  SELECT s.id, s.session_date, s.local_start, sv.name,
         s.capacity - (SELECT count(*)::integer FROM public.trainer_registrations r
                       WHERE r.session_id = s.id AND r.status IN ('reserved','attended')) AS available_seats
  FROM public.trainer_sessions AS s
  JOIN public.services AS sv ON sv.profile_id = s.profile_id AND sv.id = s.service_id
  WHERE s.profile_id = v_registration.profile_id
    AND s.service_id = v_current.service_id
    AND s.session_mode = 'group'
    AND s.session_status = 'scheduled'
    AND s.start_time > pg_catalog.clock_timestamp()
    AND s.id <> v_current.id
    AND s.capacity > (SELECT count(*) FROM public.trainer_registrations r
                      WHERE r.session_id = s.id AND r.status IN ('reserved','attended'))
  ORDER BY s.start_time;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trainer_customer_reschedule_registration(p_token_hash text, p_target_session_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_registration public.trainer_registrations%ROWTYPE;
  v_token phase2_private.trainer_registration_tokens%ROWTYPE;
  v_target public.trainer_sessions%ROWTYPE;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RETURN 'RESCHEDULE_UNAVAILABLE';
  END IF;
  IF p_token_hash IS NULL OR p_target_session_id IS NULL THEN
    RETURN 'INVALID_INPUT';
  END IF;

  SELECT t.* INTO v_token
  FROM phase2_private.trainer_registration_tokens AS t
  WHERE t.token_hash = p_token_hash
  FOR UPDATE;
  IF NOT FOUND THEN RETURN 'RESCHEDULE_UNAVAILABLE'; END IF;

  SELECT r.* INTO v_registration
  FROM public.trainer_registrations AS r
  WHERE r.id = v_token.registration_id AND r.status = 'reserved'
  FOR UPDATE;
  IF NOT FOUND THEN RETURN 'RESCHEDULE_UNAVAILABLE'; END IF;

  SELECT s.* INTO v_target
  FROM public.trainer_sessions AS s
  WHERE s.id = p_target_session_id AND s.profile_id = v_registration.profile_id
  FOR UPDATE;
  IF NOT FOUND THEN RETURN 'SESSION_UNAVAILABLE'; END IF;
  IF v_target.session_status <> 'scheduled'
     OR v_target.session_mode <> 'group'
     OR v_target.start_time <= pg_catalog.clock_timestamp()
     OR EXISTS (
       SELECT 1 FROM public.trainer_registrations r
       WHERE r.profile_id = v_registration.profile_id
         AND r.session_id = v_target.id
         AND r.customer_id = v_registration.customer_id
         AND r.status <> 'cancelled'
     ) THEN
    RETURN 'SESSION_UNAVAILABLE';
  END IF;

  BEGIN
    UPDATE public.trainer_registrations
    SET session_id = v_target.id,
        updated_at = pg_catalog.clock_timestamp()
    WHERE id = v_registration.id;
  EXCEPTION WHEN sqlstate '23514' THEN
    RETURN 'SESSION_FULL';
  END;

  RETURN 'RESCHEDULED';
END;
$function$;

ALTER FUNCTION public.trainer_customer_registration_details(text) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_customer_reschedule_alternatives(text) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_customer_reschedule_registration(text,uuid) OWNER TO booking_executor;

REVOKE ALL ON FUNCTION public.trainer_customer_registration_details(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.trainer_customer_reschedule_alternatives(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.trainer_customer_reschedule_registration(text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.trainer_customer_registration_details(text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.trainer_customer_reschedule_alternatives(text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.trainer_customer_reschedule_registration(text,uuid) TO booking_api;

RESET ROLE;
DO $temporary_postgres_cleanup$
BEGIN
  IF pg_catalog.current_setting('phase2.migration_added_postgres_membership', true) = 'true' THEN
    EXECUTE 'REVOKE booking_executor FROM postgres GRANTED BY postgres';
  END IF;
END;
$temporary_postgres_cleanup$;
REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;

COMMIT;
