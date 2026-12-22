-- Additive professional group-fitness metadata. Existing service and trainer tables remain compatible.

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

DO $owner_profile_policy$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'public' AND tablename = 'profiles' AND policyname = 'owner_profile_select'
  ) THEN
    CREATE POLICY owner_profile_select ON public.profiles FOR SELECT TO authenticated
      USING (id = auth.uid());
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'public' AND tablename = 'profiles' AND policyname = 'owner_profile_insert'
  ) THEN
    CREATE POLICY owner_profile_insert ON public.profiles FOR INSERT TO authenticated
      WITH CHECK (id = auth.uid());
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'public' AND tablename = 'profiles' AND policyname = 'owner_profile_update'
  ) THEN
    CREATE POLICY owner_profile_update ON public.profiles FOR UPDATE TO authenticated
      USING (id = auth.uid())
      WITH CHECK (id = auth.uid());
  END IF;
END;
$owner_profile_policy$;

GRANT SELECT (id, business_name, slug, address, city, customer_information, weekly_hours,
  cancellation_notice_hours, business_type, business_status)
  ON public.profiles TO authenticated;
GRANT INSERT (id, business_name, slug, business_type)
  ON public.profiles TO authenticated;
GRANT UPDATE (business_name, slug, address, city, customer_information, weekly_hours,
  cancellation_notice_hours)
  ON public.profiles TO authenticated;

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS default_capacity integer;

ALTER TABLE public.services
  DROP CONSTRAINT IF EXISTS services_description_length,
  DROP CONSTRAINT IF EXISTS services_default_capacity_check;
ALTER TABLE public.services
  ADD CONSTRAINT services_description_length CHECK (description IS NULL OR char_length(description) <= 500),
  ADD CONSTRAINT services_default_capacity_check CHECK (
    default_capacity IS NULL OR default_capacity BETWEEN 2 AND 200
  );

ALTER TABLE public.trainer_sessions
  ADD COLUMN IF NOT EXISTS capacity_override boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS capacity_override_at timestamptz,
  ADD COLUMN IF NOT EXISTS capacity_override_by uuid;

ALTER TABLE public.trainer_series
  ADD COLUMN IF NOT EXISTS capacity_override boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS capacity_override_at timestamptz,
  ADD COLUMN IF NOT EXISTS capacity_override_by uuid;

CREATE OR REPLACE FUNCTION public.trainer_owner_create_class_type(
  p_name text,
  p_description text,
  p_duration_minutes integer,
  p_price numeric,
  p_default_capacity integer
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_service_id uuid;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_profile_id AND business_type = 'trainer' AND business_status = 'active'
  ) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Active trainer business required';
  END IF;
  IF p_name IS NULL OR char_length(btrim(p_name)) NOT BETWEEN 1 AND 80
     OR char_length(coalesce(p_description, '')) > 500
     OR p_duration_minutes IS NULL OR p_duration_minutes NOT BETWEEN 1 AND 1440
     OR p_price IS NULL OR p_price < 0 OR p_price <> p_price
     OR p_default_capacity IS NULL OR p_default_capacity NOT BETWEEN 2 AND 200 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid class type';
  END IF;
  INSERT INTO public.services(profile_id, name, description, duration_minutes, price, default_capacity, is_active)
  VALUES (v_profile_id, btrim(p_name), NULLIF(btrim(coalesce(p_description, '')), ''),
          p_duration_minutes, p_price, p_default_capacity, true)
  RETURNING id INTO v_service_id;
  RETURN v_service_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trainer_owner_update_class_type(
  p_service_id uuid,
  p_name text,
  p_description text,
  p_duration_minutes integer,
  p_price numeric,
  p_default_capacity integer,
  p_is_active boolean
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_profile_id AND business_type = 'trainer' AND business_status = 'active'
  ) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Active trainer business required';
  END IF;
  IF p_service_id IS NULL OR p_name IS NULL OR char_length(btrim(p_name)) NOT BETWEEN 1 AND 80
     OR char_length(coalesce(p_description, '')) > 500
     OR p_duration_minutes IS NULL OR p_duration_minutes NOT BETWEEN 1 AND 1440
     OR p_price IS NULL OR p_price < 0 OR p_price <> p_price
     OR p_default_capacity IS NULL OR p_default_capacity NOT BETWEEN 2 AND 200
     OR p_is_active IS NULL THEN
    RETURN false;
  END IF;
  UPDATE public.services
  SET name = btrim(p_name),
      description = NULLIF(btrim(coalesce(p_description, '')), ''),
      duration_minutes = p_duration_minutes,
      price = p_price,
      default_capacity = p_default_capacity,
      is_active = p_is_active
  WHERE id = p_service_id AND profile_id = v_profile_id;
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trainer_owner_add_registration(
  p_session_id uuid,
  p_customer_name text,
  p_customer_phone text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_session public.trainer_sessions%ROWTYPE;
  v_customer_id uuid;
  v_registration_id uuid;
  v_phone text;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_customer_name IS NULL OR char_length(btrim(p_customer_name)) NOT BETWEEN 1 AND 80
     OR p_customer_phone IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid participant';
  END IF;
  v_phone := regexp_replace(btrim(p_customer_phone), '[^0-9+]', '', 'g');
  IF v_phone ~ '^05[0-9]{8}$' THEN
    v_phone := '+972' || substring(v_phone from 2);
  END IF;
  IF v_phone !~ '^\+9725[0-9]{8}$' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Israeli mobile phone required';
  END IF;
  SELECT * INTO v_session FROM public.trainer_sessions
  WHERE id = p_session_id AND profile_id = v_profile_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer session not found'; END IF;
  IF v_session.session_status <> 'scheduled' THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='Trainer session is unavailable';
  END IF;
  IF (SELECT count(*) FROM public.trainer_registrations
      WHERE session_id = v_session.id AND status IN ('reserved','attended')) >= v_session.capacity THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Trainer session is full';
  END IF;

  SELECT id INTO v_customer_id FROM public.customers
  WHERE profile_id = v_profile_id AND normalized_phone = v_phone;
  IF NOT FOUND THEN
    INSERT INTO public.customers(profile_id, name, normalized_phone)
    VALUES (v_profile_id, btrim(p_customer_name), v_phone)
    RETURNING id INTO v_customer_id;
  END IF;

  INSERT INTO public.trainer_registrations(
    profile_id, session_id, customer_id, customer_name_snapshot, customer_phone_snapshot, status
  ) VALUES (
    v_profile_id, v_session.id, v_customer_id, btrim(p_customer_name), v_phone, 'reserved'
  ) RETURNING id INTO v_registration_id;

  RETURN v_registration_id;
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='Participant is already registered';
END;
$function$;

CREATE OR REPLACE FUNCTION public.trainer_owner_reschedule_following(
  p_series_id uuid,
  p_from_date date,
  p_local_start time without time zone
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_service_id uuid;
  v_duration integer;
  v_count integer := 0;
  v_session record;
  v_resolved_start timestamptz;
  v_resolved_count integer;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_series_id IS NULL OR p_from_date IS NULL OR p_local_start IS NULL THEN
    RETURN 0;
  END IF;
  SELECT s.profile_id, s.service_id INTO v_profile_id, v_service_id
  FROM public.trainer_series s
  WHERE s.id = p_series_id AND s.profile_id = v_profile_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer series not found'; END IF;

  SELECT duration_minutes INTO v_duration
  FROM public.services WHERE id = v_service_id AND profile_id = v_profile_id;
  IF v_duration IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer service not found'; END IF;

  FOR v_session IN
    SELECT s.* FROM public.trainer_sessions s
    WHERE s.profile_id = v_profile_id AND s.series_id = p_series_id
      AND s.session_date >= p_from_date AND s.session_status = 'scheduled'
    ORDER BY s.session_date
    FOR UPDATE
  LOOP
    SELECT count(*), min(r.candidate_instant)
    INTO v_resolved_count, v_resolved_start
    FROM phase2_private.resolve_jerusalem_label(v_session.session_date + p_local_start) r;
    IF v_resolved_count <> 1 THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid local start time'; END IF;

    UPDATE public.trainer_sessions
    SET local_start = p_local_start,
        start_time = v_resolved_start,
        end_time = v_resolved_start + make_interval(mins => v_duration)
    WHERE id = v_session.id;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public.trainer_owner_create_class_type(text,text,integer,numeric,integer)
  FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_update_class_type(uuid,text,text,integer,numeric,integer,boolean)
  FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_add_registration(uuid,text,text)
  FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_reschedule_following(uuid,date,time without time zone)
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.trainer_owner_create_class_type(text,text,integer,numeric,integer)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_update_class_type(uuid,text,text,integer,numeric,integer,boolean)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_add_registration(uuid,text,text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_reschedule_following(uuid,date,time without time zone)
  TO authenticated;
REVOKE ALL ON FUNCTION public.trainer_owner_set_capacity(uuid,integer)
  FROM PUBLIC, anon, booking_api, service_role;
