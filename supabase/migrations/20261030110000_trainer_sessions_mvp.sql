BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '120s';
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
    RAISE EXCEPTION 'Trainer migration blocked: unexpected migration/executor privilege state';
  END IF;
  IF to_regclass('public.profiles') IS NULL
     OR to_regclass('public.services') IS NULL
     OR to_regclass('public.customers') IS NULL
     OR to_regclass('public.appointments') IS NULL
     OR to_regnamespace('phase2_private') IS NULL
     OR to_regprocedure('auth.uid()') IS NULL
     OR to_regprocedure('phase2_private.current_auth_uid()') IS NULL
     OR to_regprocedure('phase2_private.lock_profile_by_id(uuid)') IS NULL
     OR to_regprocedure('phase2_private.lock_profile_by_slug(text)') IS NULL
     OR to_regprocedure('phase2_private.lock_service_rows(uuid,uuid[])') IS NULL
     OR to_regprocedure('phase2_private.resolve_jerusalem_label(timestamp without time zone)') IS NULL
     OR to_regprocedure('phase2_private.validate_slot(uuid,uuid,timestamptz,uuid)') IS NULL
     OR to_regprocedure('phase2_private.pilot_writes_enabled()') IS NULL
     OR to_regprocedure('phase2_private.guard_pilot_writes()') IS NULL
     OR NOT has_function_privilege(
       'booking_executor',
       'phase2_private.current_auth_uid()',
       'EXECUTE'
     )
     OR NOT has_function_privilege(
       'booking_executor',
       'phase2_private.resolve_jerusalem_label(timestamp without time zone)',
       'EXECUTE'
     )
     OR NOT has_function_privilege(
       'booking_executor',
       'phase2_private.resolve_opening_window(uuid,date)',
       'EXECUTE'
     )
     OR NOT has_function_privilege(
       'booking_executor',
       'phase2_private.validate_slot(uuid,uuid,timestamptz,uuid)',
       'EXECUTE'
     )
     OR NOT has_function_privilege(
       'booking_executor',
       'phase2_private.pilot_writes_enabled()',
       'EXECUTE'
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_trigger
       WHERE tgrelid = 'public.appointments'::regclass
         AND tgname = 'phase2b_pilot_write_gate_appointments'
         AND NOT tgisinternal AND tgenabled = 'O'
     ) THEN
    RAISE EXCEPTION 'Trainer migration blocked: required Phase 2B dependencies are missing';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_executor' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_api' AND rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) THEN
    RAISE EXCEPTION 'Trainer migration blocked: booking role attributes differ from the approved boundary';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_extension WHERE extname = 'btree_gist'
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.profiles'::regclass
         AND conname = 'profiles_business_type_check' AND convalidated
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint
       WHERE conrelid = 'public.profiles'::regclass
         AND conname = 'profiles_business_status_check' AND convalidated
     ) THEN
    RAISE EXCEPTION 'Trainer migration blocked: business-type, activation, or GiST foundation is missing';
  END IF;
  IF to_regclass('public.trainer_series') IS NOT NULL
     OR to_regclass('public.trainer_sessions') IS NOT NULL
     OR to_regclass('public.trainer_registrations') IS NOT NULL
     OR to_regclass('phase2_private.trainer_registration_tokens') IS NOT NULL THEN
    RAISE EXCEPTION 'Trainer migration blocked: trainer objects already exist; inspect schema drift';
  END IF;
END;
$preflight$;

GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;

CREATE TABLE public.trainer_series (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL,
  service_id uuid NOT NULL,
  weekday smallint NOT NULL CHECK (weekday BETWEEN 0 AND 6),
  starts_on date NOT NULL,
  ends_on date NOT NULL,
  local_start time without time zone NOT NULL,
  session_mode text NOT NULL CHECK (session_mode IN ('individual', 'group')),
  capacity integer NOT NULL CHECK (
    (session_mode = 'individual' AND capacity = 1)
    OR (session_mode = 'group' AND capacity BETWEEN 2 AND 200)
  ),
  series_status text NOT NULL DEFAULT 'active'
    CHECK (series_status IN ('active', 'cancelled')),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT trainer_series_date_range_check CHECK (ends_on >= starts_on),
  CONSTRAINT trainer_series_profile_id_id_key UNIQUE (profile_id, id),
  CONSTRAINT trainer_series_profile_fkey
    FOREIGN KEY (profile_id) REFERENCES public.profiles(id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT trainer_series_service_fkey
    FOREIGN KEY (profile_id, service_id) REFERENCES public.services(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE public.trainer_sessions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL,
  series_id uuid,
  service_id uuid NOT NULL,
  session_date date NOT NULL,
  local_start time without time zone NOT NULL,
  start_time timestamptz NOT NULL,
  end_time timestamptz NOT NULL,
  duration_minutes_snapshot integer NOT NULL CHECK (duration_minutes_snapshot > 0),
  price_snapshot numeric NOT NULL CHECK (
    price_snapshot >= 0
    AND price_snapshot <> 'NaN'::numeric
    AND price_snapshot <> 'Infinity'::numeric
    AND price_snapshot <> '-Infinity'::numeric
  ),
  session_mode text NOT NULL CHECK (session_mode IN ('individual', 'group')),
  capacity integer NOT NULL CHECK (
    (session_mode = 'individual' AND capacity = 1)
    OR (session_mode = 'group' AND capacity BETWEEN 2 AND 200)
  ),
  session_status text NOT NULL DEFAULT 'scheduled'
    CHECK (session_status IN ('scheduled', 'cancelled', 'completed')),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT trainer_sessions_end_after_start CHECK (
    isfinite(start_time) AND isfinite(end_time) AND end_time > start_time
    AND extract(epoch FROM (end_time - start_time)) = duration_minutes_snapshot::numeric * 60
  ),
  CONSTRAINT trainer_sessions_profile_id_id_key UNIQUE (profile_id, id),
  CONSTRAINT trainer_sessions_profile_fkey
    FOREIGN KEY (profile_id) REFERENCES public.profiles(id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT trainer_sessions_service_fkey
    FOREIGN KEY (profile_id, service_id) REFERENCES public.services(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT trainer_sessions_series_fkey
    FOREIGN KEY (profile_id, series_id) REFERENCES public.trainer_series(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT trainer_sessions_no_overlap EXCLUDE USING gist (
    profile_id WITH =,
    tstzrange(start_time, end_time, '[)') WITH &&
  ) WHERE (session_status = 'scheduled')
);
CREATE UNIQUE INDEX trainer_sessions_series_date_key
  ON public.trainer_sessions(series_id, session_date)
  WHERE series_id IS NOT NULL;
CREATE INDEX trainer_sessions_public_schedule_idx
  ON public.trainer_sessions(profile_id, session_date, start_time)
  WHERE session_status = 'scheduled';

CREATE TABLE public.trainer_registrations (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL,
  session_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  customer_name_snapshot text NOT NULL CHECK (pg_catalog.length(pg_catalog.btrim(customer_name_snapshot)) BETWEEN 1 AND 80),
  customer_phone_snapshot text NOT NULL CHECK (customer_phone_snapshot ~ '^\+9725[0-9]{8}$'),
  status text NOT NULL DEFAULT 'reserved'
    CHECK (status IN ('reserved', 'attended', 'cancelled', 'no_show')),
  cancelled_at timestamptz,
  cancellation_reason text CHECK (cancellation_reason IS NULL OR pg_catalog.length(cancellation_reason) <= 500),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT trainer_registrations_profile_session_customer_key
    UNIQUE (profile_id, session_id, customer_id),
  CONSTRAINT trainer_registrations_profile_session_fkey
    FOREIGN KEY (profile_id, session_id) REFERENCES public.trainer_sessions(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT trainer_registrations_profile_customer_fkey
    FOREIGN KEY (profile_id, customer_id) REFERENCES public.customers(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT trainer_registrations_cancel_state_check
    CHECK ((status = 'cancelled' AND cancelled_at IS NOT NULL)
        OR (status <> 'cancelled' AND cancelled_at IS NULL))
);
CREATE INDEX trainer_registrations_session_status_idx
  ON public.trainer_registrations(session_id, status);

CREATE TABLE phase2_private.trainer_registration_tokens (
  registration_id uuid PRIMARY KEY
    REFERENCES public.trainer_registrations(id) ON DELETE CASCADE,
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL
);

ALTER TABLE public.trainer_series ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trainer_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trainer_registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE phase2_private.trainer_registration_tokens ENABLE ROW LEVEL SECURITY;

CREATE POLICY trainer_series_executor_all ON public.trainer_series
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY trainer_sessions_executor_all ON public.trainer_sessions
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY trainer_registrations_executor_all ON public.trainer_registrations
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY trainer_tokens_executor_all ON phase2_private.trainer_registration_tokens
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);

REVOKE ALL ON TABLE public.trainer_series, public.trainer_sessions, public.trainer_registrations
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON TABLE phase2_private.trainer_registration_tokens
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
DO $trainer_column_revokes$
DECLARE
  v_table regclass;
  v_columns text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'public.trainer_series'::regclass,
    'public.trainer_sessions'::regclass,
    'public.trainer_registrations'::regclass,
    'phase2_private.trainer_registration_tokens'::regclass
  ] LOOP
    SELECT pg_catalog.string_agg(pg_catalog.format('%I', a.attname), ', ' ORDER BY a.attnum)
    INTO v_columns
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_table AND a.attnum > 0 AND NOT a.attisdropped;
    EXECUTE pg_catalog.format(
      'REVOKE SELECT (%1$s), INSERT (%1$s), UPDATE (%1$s), REFERENCES (%1$s) ON TABLE %2$s FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role',
      v_columns, v_table
    );
  END LOOP;
END;
$trainer_column_revokes$;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.trainer_series, public.trainer_sessions,
  public.trainer_registrations TO booking_executor;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE phase2_private.trainer_registration_tokens TO booking_executor;

GRANT USAGE ON SCHEMA public, phase2_private TO booking_executor;
GRANT USAGE ON SCHEMA public TO booking_api;
GRANT SELECT ON public.profiles, public.services, public.customers TO booking_executor;
GRANT INSERT ON public.customers TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_profile_by_id(uuid) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_profile_by_slug(text) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_service_rows(uuid,uuid[]) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_customer(uuid,text,uuid) TO booking_executor;

CREATE FUNCTION phase2_private.guard_trainer_session_capacity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_occupied integer;
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.capacity < OLD.capacity THEN
    SELECT count(*) INTO v_occupied
    FROM public.trainer_registrations AS r
    WHERE r.session_id = OLD.id AND r.status IN ('reserved', 'attended');
    IF NEW.capacity < v_occupied THEN
      RAISE EXCEPTION USING ERRCODE = '23514',
        MESSAGE = 'Capacity cannot be reduced below reserved and attended registrations';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE FUNCTION phase2_private.guard_trainer_registration_capacity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_session public.trainer_sessions%ROWTYPE;
  v_occupied integer;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'Pilot writes are disabled';
  END IF;
  IF NEW.status NOT IN ('reserved', 'attended') THEN RETURN NEW; END IF;
  SELECT * INTO v_session
  FROM public.trainer_sessions AS s
  WHERE s.id = NEW.session_id AND s.profile_id = NEW.profile_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Trainer session is unavailable';
  END IF;
  IF v_session.session_status <> 'scheduled'
     AND NOT (TG_OP = 'UPDATE' AND v_session.session_status = 'completed'
       AND OLD.status = 'reserved' AND NEW.status IN ('attended', 'no_show')) THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Trainer session is unavailable';
  END IF;
  SELECT count(*) INTO v_occupied
  FROM public.trainer_registrations AS r
  WHERE r.session_id = NEW.session_id
    AND r.status IN ('reserved', 'attended')
    AND r.id IS DISTINCT FROM NEW.id;
  IF v_occupied >= v_session.capacity THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'Trainer session is full';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER trainer_sessions_capacity_guard
BEFORE UPDATE OF capacity ON public.trainer_sessions
FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_trainer_session_capacity();
CREATE TRIGGER trainer_registrations_capacity_guard
BEFORE INSERT OR UPDATE OF status, session_id ON public.trainer_registrations
FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_trainer_registration_capacity();
CREATE TRIGGER phase2b_pilot_write_gate_trainer_series
  BEFORE INSERT OR UPDATE OR DELETE ON public.trainer_series
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();
CREATE TRIGGER phase2b_pilot_write_gate_trainer_sessions
  BEFORE INSERT OR UPDATE OR DELETE ON public.trainer_sessions
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();
CREATE TRIGGER phase2b_pilot_write_gate_trainer_registrations
  BEFORE INSERT OR UPDATE OR DELETE ON public.trainer_registrations
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();
CREATE TRIGGER phase2b_pilot_write_gate_trainer_tokens
  BEFORE INSERT OR UPDATE OR DELETE ON phase2_private.trainer_registration_tokens
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();

CREATE FUNCTION phase2_private.require_active_trainer(p_profile_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles AS p
    WHERE p.id = p_profile_id
      AND p.business_type = 'trainer'
      AND p.business_status = 'active'
  )
$function$;

CREATE FUNCTION phase2_private.create_trainer_session(
  p_profile_id uuid,
  p_service_id uuid,
  p_local_date date,
  p_local_start time without time zone,
  p_session_mode text,
  p_capacity integer,
  p_series_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_resolution_count bigint;
  v_start timestamptz;
  v_check record;
  v_session_id uuid;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'Pilot writes are disabled';
  END IF;
  IF NOT phase2_private.lock_profile_by_id(p_profile_id)
     OR NOT phase2_private.require_active_trainer(p_profile_id) THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Active trainer business required';
  END IF;
  IF p_session_mode NOT IN ('individual', 'group')
     OR (p_session_mode = 'individual' AND p_capacity <> 1)
     OR (p_session_mode = 'group' AND p_capacity NOT BETWEEN 2 AND 200) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid trainer session capacity';
  END IF;
  IF phase2_private.lock_service_rows(p_profile_id, ARRAY[p_service_id]) <> 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Active business service required';
  END IF;

  SELECT count(*), min(r.candidate_instant)
  INTO v_resolution_count, v_start
  FROM phase2_private.resolve_jerusalem_label(p_local_date + p_local_start) AS r;
  IF v_resolution_count <> 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Trainer session time is ambiguous or invalid';
  END IF;
  SELECT * INTO v_check
  FROM phase2_private.validate_slot(p_profile_id, p_service_id, v_start, NULL);
  IF v_check.result_code <> 'OK' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Trainer session is outside business availability';
  END IF;

  INSERT INTO public.trainer_sessions (
    profile_id, series_id, service_id, session_date, local_start,
    start_time, end_time, duration_minutes_snapshot, price_snapshot,
    session_mode, capacity
  ) VALUES (
    p_profile_id, p_series_id, p_service_id, p_local_date, p_local_start,
    v_start, v_check.validated_end_at, v_check.validated_duration,
    v_check.validated_price, p_session_mode, p_capacity
  ) RETURNING id INTO v_session_id;
  RETURN v_session_id;
END;
$function$;

CREATE FUNCTION phase2_private.materialize_trainer_series(
  p_profile_id uuid,
  p_series_id uuid,
  p_through_date date
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_series public.trainer_series%ROWTYPE;
  v_occurrence date;
  v_created integer := 0;
  v_start_count bigint;
  v_start timestamptz;
  v_check record;
BEGIN
  SELECT * INTO v_series
  FROM public.trainer_series AS s
  WHERE s.id = p_series_id AND s.profile_id = p_profile_id;
  IF NOT FOUND OR v_series.series_status <> 'active' THEN
    RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Active trainer series not found';
  END IF;
  IF p_through_date IS NULL
     OR p_through_date > (pg_catalog.clock_timestamp() AT TIME ZONE 'Asia/Jerusalem')::date + 90 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Recurrence horizon exceeds 90 days';
  END IF;
  IF NOT phase2_private.lock_profile_by_id(p_profile_id)
     OR NOT phase2_private.require_active_trainer(p_profile_id)
     OR phase2_private.lock_service_rows(p_profile_id, ARRAY[v_series.service_id]) <> 1 THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Active trainer business and service required';
  END IF;
  SELECT * INTO v_series
  FROM public.trainer_series AS s
  WHERE s.id = p_series_id AND s.profile_id = p_profile_id
  FOR UPDATE;

  FOR v_occurrence IN
    SELECT d::date
    FROM pg_catalog.generate_series(
      GREATEST(v_series.starts_on, (pg_catalog.clock_timestamp() AT TIME ZONE 'Asia/Jerusalem')::date),
      LEAST(v_series.ends_on, p_through_date),
      interval '1 day'
    ) AS days(d)
    WHERE extract(dow FROM d)::smallint = v_series.weekday
  LOOP
    SELECT count(*), min(r.candidate_instant)
    INTO v_start_count, v_start
    FROM phase2_private.resolve_jerusalem_label(v_occurrence + v_series.local_start) AS r;
    IF v_start_count <> 1 THEN CONTINUE; END IF;
    SELECT * INTO v_check
    FROM phase2_private.validate_slot(v_series.profile_id, v_series.service_id, v_start, NULL);
    IF v_check.result_code <> 'OK' THEN CONTINUE; END IF;

    INSERT INTO public.trainer_sessions (
      profile_id, series_id, service_id, session_date, local_start,
      start_time, end_time, duration_minutes_snapshot, price_snapshot,
      session_mode, capacity
    ) VALUES (
      v_series.profile_id, v_series.id, v_series.service_id, v_occurrence,
      v_series.local_start, v_start, v_check.validated_end_at,
      v_check.validated_duration, v_check.validated_price,
      v_series.session_mode, v_series.capacity
    ) ON CONFLICT DO NOTHING;
    IF FOUND THEN v_created := v_created + 1; END IF;
  END LOOP;
  RETURN v_created;
END;
$function$;

CREATE FUNCTION public.trainer_public_sessions(
  p_slug text,
  p_from date,
  p_through date,
  p_limit integer DEFAULT 100
)
RETURNS TABLE(
  session_id uuid,
  session_date date,
  start_time timestamptz,
  end_time timestamptz,
  session_mode text,
  capacity integer,
  reserved_seats integer,
  available_seats integer,
  service_id uuid,
  service_name text,
  price numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_slug IS NULL OR p_from IS NULL OR p_through IS NULL
     OR p_through < p_from OR p_through > p_from + 60
     OR p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT s.id, s.session_date, s.start_time, s.end_time, s.session_mode,
         s.capacity,
         count(r.id) FILTER (WHERE r.status IN ('reserved', 'attended'))::integer,
         greatest(0, s.capacity - count(r.id) FILTER (WHERE r.status IN ('reserved', 'attended'))::integer),
         s.service_id, service.name, s.price_snapshot
  FROM public.trainer_sessions AS s
  JOIN public.profiles AS p ON p.id = s.profile_id
  JOIN public.services AS service ON service.id = s.service_id AND service.profile_id = s.profile_id
  LEFT JOIN public.trainer_registrations AS r ON r.session_id = s.id
  WHERE p.slug = p_slug AND p.business_type = 'trainer' AND p.business_status = 'active'
    AND s.session_status = 'scheduled'
    AND s.start_time > pg_catalog.clock_timestamp()
    AND service.is_active
    AND s.session_date BETWEEN p_from AND p_through
  GROUP BY s.id, service.name
  ORDER BY s.start_time, s.id
  LIMIT p_limit;
END;
$function$;

CREATE FUNCTION public.trainer_book_session(
  p_slug text,
  p_session_id uuid,
  p_customer_name text,
  p_normalized_phone text,
  p_token_hash text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_service_id uuid;
  v_service_active boolean;
  v_session public.trainer_sessions%ROWTYPE;
  v_customer_id uuid;
  v_registration_id uuid;
  v_existing_status text;
  v_has_existing boolean;
  v_occupied integer;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN RETURN 'PILOT_CLOSED'; END IF;
  IF p_customer_name IS NULL OR pg_catalog.length(pg_catalog.btrim(p_customer_name)) NOT BETWEEN 1 AND 80
     OR p_normalized_phone IS NULL OR p_normalized_phone !~ '^\+9725[0-9]{8}$'
     OR p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN
    RETURN 'INVALID_INPUT';
  END IF;

  v_profile_id := phase2_private.lock_profile_by_slug(p_slug);
  IF v_profile_id IS NULL OR NOT phase2_private.require_active_trainer(v_profile_id) THEN
    RETURN 'SESSION_UNAVAILABLE';
  END IF;
  SELECT s.service_id INTO v_service_id
  FROM public.trainer_sessions AS s
  WHERE s.id = p_session_id AND s.profile_id = v_profile_id;
  IF NOT FOUND OR phase2_private.lock_service_rows(v_profile_id, ARRAY[v_service_id]) <> 1 THEN
    RETURN 'SESSION_UNAVAILABLE';
  END IF;
  SELECT s.is_active INTO v_service_active
  FROM public.services AS s
  WHERE s.id = v_service_id AND s.profile_id = v_profile_id;
  IF NOT FOUND OR NOT v_service_active THEN RETURN 'SESSION_UNAVAILABLE'; END IF;
  SELECT * INTO v_session
  FROM public.trainer_sessions AS s
  WHERE s.id = p_session_id AND s.profile_id = v_profile_id
  FOR UPDATE;
  IF NOT FOUND OR v_session.session_status <> 'scheduled'
     OR v_session.start_time <= pg_catalog.clock_timestamp() THEN
    RETURN 'SESSION_UNAVAILABLE';
  END IF;

  INSERT INTO public.customers(profile_id, name, normalized_phone)
  VALUES (v_profile_id, pg_catalog.btrim(p_customer_name), p_normalized_phone)
  ON CONFLICT (profile_id, normalized_phone) DO NOTHING
  RETURNING id INTO v_customer_id;
  IF v_customer_id IS NULL THEN
    v_customer_id := phase2_private.lock_customer(v_profile_id, p_normalized_phone, NULL);
  END IF;
  IF v_customer_id IS NULL THEN RETURN 'INTERNAL_ERROR'; END IF;

  SELECT r.id, r.status INTO v_registration_id, v_existing_status
  FROM public.trainer_registrations AS r
  WHERE r.session_id = v_session.id AND r.customer_id = v_customer_id
  FOR UPDATE;
  v_has_existing := FOUND;
  IF FOUND AND v_existing_status IN ('reserved', 'attended') THEN
    RETURN 'ALREADY_REGISTERED';
  END IF;

  SELECT count(*) INTO v_occupied
  FROM public.trainer_registrations AS r
  WHERE r.session_id = v_session.id AND r.status IN ('reserved', 'attended');
  IF v_occupied >= v_session.capacity THEN RETURN 'SESSION_FULL'; END IF;

  IF v_has_existing THEN
    UPDATE public.trainer_registrations
    SET status = 'reserved', cancelled_at = NULL,
        customer_name_snapshot = pg_catalog.btrim(p_customer_name),
        customer_phone_snapshot = p_normalized_phone,
        updated_at = pg_catalog.clock_timestamp()
    WHERE id = v_registration_id;
    UPDATE phase2_private.trainer_registration_tokens
    SET token_hash = p_token_hash, expires_at = v_session.end_time + interval '30 days'
    WHERE registration_id = v_registration_id;
    IF NOT FOUND THEN
      INSERT INTO phase2_private.trainer_registration_tokens(registration_id, token_hash, expires_at)
      VALUES (v_registration_id, p_token_hash, v_session.end_time + interval '30 days');
    END IF;
  ELSE
    INSERT INTO public.trainer_registrations(
      profile_id, session_id, customer_id, customer_name_snapshot, customer_phone_snapshot
    ) VALUES (
      v_profile_id, v_session.id, v_customer_id,
      pg_catalog.btrim(p_customer_name), p_normalized_phone
    ) RETURNING id INTO v_registration_id;
    INSERT INTO phase2_private.trainer_registration_tokens(registration_id, token_hash, expires_at)
    VALUES (v_registration_id, p_token_hash, v_session.end_time + interval '30 days');
  END IF;
  RETURN 'BOOKED';
EXCEPTION
  WHEN exclusion_violation THEN RETURN 'SESSION_CONFLICT';
  WHEN deadlock_detected THEN RETURN 'SESSION_CONFLICT';
  WHEN OTHERS THEN RETURN 'INTERNAL_ERROR';
END;
$function$;

CREATE FUNCTION public.trainer_cancel_registration(p_token_hash text, p_reason text DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_session_id uuid;
  v_profile_id uuid;
  v_service_id uuid;
  v_registration_id uuid;
  v_status text;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN RETURN 'PILOT_CLOSED'; END IF;
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$'
     OR (p_reason IS NOT NULL AND pg_catalog.length(p_reason) > 500) THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;
  SELECT s.id, s.profile_id, s.service_id INTO v_session_id, v_profile_id, v_service_id
  FROM phase2_private.trainer_registration_tokens AS token
  JOIN public.trainer_registrations AS r ON r.id = token.registration_id
  JOIN public.trainer_sessions AS s ON s.id = r.session_id
  WHERE token.token_hash = p_token_hash
    AND token.expires_at > pg_catalog.clock_timestamp();
  IF NOT FOUND THEN RETURN 'CANCELLATION_UNAVAILABLE'; END IF;
  IF NOT phase2_private.lock_profile_by_id(v_profile_id) THEN RETURN 'CANCELLATION_UNAVAILABLE'; END IF;
  IF phase2_private.lock_service_rows(v_profile_id, ARRAY[v_service_id]) <> 1 THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;
  PERFORM 1 FROM public.trainer_sessions
  WHERE id = v_session_id AND profile_id = v_profile_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'CANCELLATION_UNAVAILABLE'; END IF;
  SELECT r.id, r.status INTO v_registration_id, v_status
  FROM public.trainer_registrations AS r
  JOIN phase2_private.trainer_registration_tokens AS token ON token.registration_id = r.id
  WHERE r.session_id = v_session_id AND token.token_hash = p_token_hash
    AND token.expires_at > pg_catalog.clock_timestamp()
  FOR UPDATE OF r;
  IF NOT FOUND OR v_status <> 'reserved' THEN RETURN 'CANCELLATION_UNAVAILABLE'; END IF;
  UPDATE public.trainer_registrations
  SET status = 'cancelled', cancelled_at = pg_catalog.clock_timestamp(),
      cancellation_reason = NULLIF(pg_catalog.btrim(p_reason), ''),
      updated_at = pg_catalog.clock_timestamp()
  WHERE id = v_registration_id AND status = 'reserved';
  DELETE FROM phase2_private.trainer_registration_tokens WHERE registration_id = v_registration_id;
  RETURN 'CANCELLED';
EXCEPTION WHEN OTHERS THEN RETURN 'CANCELLATION_UNAVAILABLE';
END;
$function$;

CREATE FUNCTION public.trainer_owner_create_session(
  p_service_id uuid,
  p_local_date date,
  p_local_start time without time zone,
  p_session_mode text,
  p_capacity integer
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  RETURN phase2_private.create_trainer_session(
    v_profile_id, p_service_id, p_local_date, p_local_start,
    p_session_mode, p_capacity, NULL
  );
END;
$function$;

CREATE FUNCTION public.trainer_owner_list_sessions(p_from date, p_through date)
RETURNS TABLE(
  session_id uuid,
  service_id uuid,
  service_name text,
  session_date date,
  start_time timestamptz,
  end_time timestamptz,
  session_mode text,
  capacity integer,
  occupied_seats integer,
  session_status text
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
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required';
  END IF;
  IF p_from IS NULL OR p_through IS NULL OR p_through < p_from OR p_through > p_from + 90 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid trainer session date range';
  END IF;
  RETURN QUERY
  SELECT s.id, s.service_id, service.name, s.session_date, s.start_time, s.end_time,
         s.session_mode, s.capacity,
         count(r.id) FILTER (WHERE r.status IN ('reserved', 'attended'))::integer,
         s.session_status
  FROM public.trainer_sessions AS s
  JOIN public.services AS service ON service.id = s.service_id AND service.profile_id = s.profile_id
  LEFT JOIN public.trainer_registrations AS r ON r.session_id = s.id
  WHERE s.profile_id = v_profile_id AND s.session_date BETWEEN p_from AND p_through
  GROUP BY s.id, service.name
  ORDER BY s.start_time, s.id;
END;
$function$;

CREATE FUNCTION public.trainer_owner_list_registrations(p_session_id uuid)
RETURNS TABLE(
  registration_id uuid,
  customer_id uuid,
  customer_name text,
  customer_phone text,
  registration_status text,
  registered_at timestamptz,
  cancelled_at timestamptz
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
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.trainer_sessions AS s
    WHERE s.id = p_session_id AND s.profile_id = v_profile_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer session not found';
  END IF;
  RETURN QUERY
  SELECT r.id, r.customer_id, r.customer_name_snapshot, r.customer_phone_snapshot,
         r.status, r.created_at, r.cancelled_at
  FROM public.trainer_registrations AS r
  WHERE r.session_id = p_session_id AND r.profile_id = v_profile_id
  ORDER BY r.created_at, r.id;
END;
$function$;

CREATE FUNCTION public.trainer_owner_create_series(
  p_service_id uuid,
  p_weekday smallint,
  p_starts_on date,
  p_ends_on date,
  p_local_start time without time zone,
  p_session_mode text,
  p_capacity integer
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_series_id uuid;
  v_created integer;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_weekday NOT BETWEEN 0 AND 6 OR p_starts_on IS NULL OR p_ends_on IS NULL
     OR p_ends_on < p_starts_on OR p_ends_on > p_starts_on + 365 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid trainer recurrence range';
  END IF;
  IF NOT phase2_private.lock_profile_by_id(v_profile_id)
     OR NOT phase2_private.require_active_trainer(v_profile_id)
     OR phase2_private.lock_service_rows(v_profile_id, ARRAY[p_service_id]) <> 1 THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Active trainer business and service required';
  END IF;
  INSERT INTO public.trainer_series(
    profile_id, service_id, weekday, starts_on, ends_on, local_start,
    session_mode, capacity
  ) VALUES (
    v_profile_id, p_service_id, p_weekday, p_starts_on, p_ends_on,
    p_local_start, p_session_mode, p_capacity
  ) RETURNING id INTO v_series_id;
  v_created := phase2_private.materialize_trainer_series(
    v_profile_id, v_series_id,
    least(p_ends_on, (pg_catalog.clock_timestamp() AT TIME ZONE 'Asia/Jerusalem')::date + 90)
  );
  RETURN v_series_id;
END;
$function$;

CREATE FUNCTION public.trainer_owner_extend_series(p_series_id uuid, p_through_date date)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_series_profile uuid;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  SELECT s.profile_id INTO v_series_profile
  FROM public.trainer_series AS s WHERE s.id = p_series_id;
  IF NOT FOUND OR v_series_profile <> v_profile_id THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer series not found';
  END IF;
  RETURN phase2_private.materialize_trainer_series(v_profile_id, p_series_id, p_through_date);
END;
$function$;

CREATE FUNCTION public.trainer_owner_cancel_series(p_series_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_service_id uuid;
BEGIN
  IF v_profile_id IS NULL OR NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer business not found';
  END IF;
  SELECT service_id INTO v_service_id FROM public.trainer_series
  WHERE id = p_series_id AND profile_id = v_profile_id;
  IF NOT FOUND OR phase2_private.lock_service_rows(v_profile_id, ARRAY[v_service_id]) <> 1 THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer series not found';
  END IF;
  PERFORM 1 FROM public.trainer_series
  WHERE id = p_series_id AND profile_id = v_profile_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Trainer series not found'; END IF;

  UPDATE public.trainer_series SET series_status = 'cancelled'
  WHERE id = p_series_id AND profile_id = v_profile_id;
  UPDATE public.trainer_sessions
  SET session_status = 'cancelled'
  WHERE series_id = p_series_id AND profile_id = v_profile_id
    AND session_status = 'scheduled'
    AND start_time > pg_catalog.clock_timestamp();
  UPDATE public.trainer_registrations AS r
  SET status = 'cancelled', cancelled_at = pg_catalog.clock_timestamp(),
      updated_at = pg_catalog.clock_timestamp()
  FROM public.trainer_sessions AS s
  WHERE s.id = r.session_id AND s.series_id = p_series_id
    AND r.profile_id = v_profile_id AND r.status = 'reserved'
    AND s.session_status = 'cancelled'
    AND s.start_time > pg_catalog.clock_timestamp();
  DELETE FROM phase2_private.trainer_registration_tokens AS token
  USING public.trainer_registrations AS r, public.trainer_sessions AS s
  WHERE token.registration_id = r.id AND r.session_id = s.id
    AND s.series_id = p_series_id AND r.status = 'cancelled'
    AND s.start_time > pg_catalog.clock_timestamp();
  RETURN true;
END;
$function$;

CREATE FUNCTION public.trainer_owner_set_capacity(p_session_id uuid, p_capacity integer)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_session public.trainer_sessions%ROWTYPE;
  v_occupied integer;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer business not found';
  END IF;
  SELECT * INTO v_session FROM public.trainer_sessions
  WHERE id = p_session_id AND profile_id = v_profile_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Trainer session not found'; END IF;
  IF p_capacity IS NULL
     OR (v_session.session_mode = 'individual' AND p_capacity <> 1)
     OR (v_session.session_mode = 'group' AND p_capacity NOT BETWEEN 2 AND 200) THEN
    RETURN false;
  END IF;
  SELECT count(*) INTO v_occupied FROM public.trainer_registrations
  WHERE session_id = p_session_id AND status IN ('reserved', 'attended');
  IF p_capacity < v_occupied THEN
    RETURN false;
  END IF;
  UPDATE public.trainer_sessions SET capacity = p_capacity WHERE id = p_session_id;
  RETURN true;
END;
$function$;

CREATE FUNCTION public.trainer_owner_reschedule_session(
  p_session_id uuid,
  p_local_date date,
  p_local_start time without time zone
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_service_id uuid;
  v_session public.trainer_sessions%ROWTYPE;
  v_resolution_count bigint;
  v_start timestamptz;
  v_check record;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  SELECT service_id INTO v_service_id FROM public.trainer_sessions
  WHERE id = p_session_id AND profile_id = v_profile_id;
  IF NOT FOUND OR NOT phase2_private.lock_profile_by_id(v_profile_id)
      OR NOT phase2_private.require_active_trainer(v_profile_id)
     OR phase2_private.lock_service_rows(v_profile_id, ARRAY[v_service_id]) <> 1 THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer session not found';
  END IF;
  SELECT * INTO v_session FROM public.trainer_sessions
  WHERE id = p_session_id AND profile_id = v_profile_id FOR UPDATE;
  IF NOT FOUND OR v_session.session_status <> 'scheduled' THEN
    RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Trainer session unavailable';
  END IF;
  SELECT count(*), min(r.candidate_instant) INTO v_resolution_count, v_start
  FROM phase2_private.resolve_jerusalem_label(p_local_date + p_local_start) AS r;
  IF v_resolution_count <> 1 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Trainer session time is ambiguous or invalid';
  END IF;
  SELECT * INTO v_check
  FROM phase2_private.validate_slot(v_profile_id, v_service_id, v_start, NULL);
  IF v_check.result_code <> 'OK' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Trainer session outside availability';
  END IF;
  UPDATE public.trainer_sessions
  SET session_date = p_local_date, local_start = p_local_start,
      start_time = v_start, end_time = v_check.validated_end_at,
      duration_minutes_snapshot = v_check.validated_duration,
      price_snapshot = v_check.validated_price
  WHERE id = p_session_id;
  RETURN true;
END;
$function$;

CREATE FUNCTION public.trainer_owner_cancel_session(p_session_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_locked_profile uuid;
BEGIN
  IF v_profile_id IS NULL OR NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer business not found';
  END IF;
  PERFORM 1 FROM public.trainer_sessions
  WHERE id = p_session_id AND profile_id = v_profile_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Trainer session not found'; END IF;
  UPDATE public.trainer_sessions SET session_status = 'cancelled'
  WHERE id = p_session_id AND profile_id = v_profile_id;
  UPDATE public.trainer_registrations
  SET status = 'cancelled', cancelled_at = pg_catalog.clock_timestamp(),
      updated_at = pg_catalog.clock_timestamp()
  WHERE session_id = p_session_id AND status = 'reserved';
  DELETE FROM phase2_private.trainer_registration_tokens
  WHERE registration_id IN (
    SELECT id FROM public.trainer_registrations
    WHERE session_id = p_session_id AND status = 'cancelled'
  );
  RETURN true;
END;
$function$;

CREATE FUNCTION public.trainer_owner_complete_session(p_session_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_end_time timestamptz;
BEGIN
  IF v_profile_id IS NULL OR NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer business not found';
  END IF;
  SELECT end_time INTO v_end_time
  FROM public.trainer_sessions
  WHERE id = p_session_id AND profile_id = v_profile_id AND session_status = 'scheduled'
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Trainer session not found'; END IF;
  IF pg_catalog.clock_timestamp() < v_end_time THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Trainer session has not ended';
  END IF;
  UPDATE public.trainer_sessions SET session_status = 'completed'
  WHERE id = p_session_id AND profile_id = v_profile_id;
  RETURN true;
END;
$function$;

CREATE FUNCTION public.trainer_owner_set_registration_status(p_registration_id uuid, p_status text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_session_id uuid;
  v_end_time timestamptz;
BEGIN
  IF v_profile_id IS NULL OR NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Trainer business not found';
  END IF;
  SELECT r.session_id INTO v_session_id
  FROM public.trainer_registrations AS r
  WHERE r.id = p_registration_id AND r.profile_id = v_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Registration not found'; END IF;
  SELECT end_time INTO v_end_time FROM public.trainer_sessions
  WHERE id = v_session_id AND profile_id = v_profile_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Session not found'; END IF;
  IF p_status IS NULL OR p_status NOT IN ('attended', 'no_show', 'cancelled') THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid registration transition';
  END IF;
  IF p_status IN ('attended', 'no_show') AND pg_catalog.clock_timestamp() < v_end_time THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Attendance can be recorded after session end';
  END IF;
  UPDATE public.trainer_registrations
  SET status = p_status,
      cancelled_at = CASE WHEN p_status = 'cancelled' THEN pg_catalog.clock_timestamp() ELSE NULL END,
      updated_at = pg_catalog.clock_timestamp()
  WHERE id = p_registration_id AND profile_id = v_profile_id;
  IF p_status <> 'reserved' THEN
    DELETE FROM phase2_private.trainer_registration_tokens WHERE registration_id = p_registration_id;
  END IF;
  RETURN true;
END;
$function$;

ALTER FUNCTION phase2_private.guard_trainer_session_capacity() OWNER TO booking_executor;
ALTER FUNCTION phase2_private.guard_trainer_registration_capacity() OWNER TO booking_executor;
ALTER FUNCTION phase2_private.require_active_trainer(uuid) OWNER TO booking_executor;
ALTER FUNCTION phase2_private.create_trainer_session(uuid,uuid,date,time without time zone,text,integer,uuid) OWNER TO booking_executor;
ALTER FUNCTION phase2_private.materialize_trainer_series(uuid,uuid,date) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_public_sessions(text,date,date,integer) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_book_session(text,uuid,text,text,text) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_cancel_registration(text,text) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_create_session(uuid,date,time without time zone,text,integer) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_list_sessions(date,date) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_list_registrations(uuid) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_create_series(uuid,smallint,date,date,time without time zone,text,integer) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_extend_series(uuid,date) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_cancel_series(uuid) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_set_capacity(uuid,integer) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_reschedule_session(uuid,date,time without time zone) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_cancel_session(uuid) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_complete_session(uuid) OWNER TO booking_executor;
ALTER FUNCTION public.trainer_owner_set_registration_status(uuid,text) OWNER TO booking_executor;

REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;
SET ROLE booking_executor;

REVOKE ALL ON FUNCTION phase2_private.guard_trainer_session_capacity() FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.guard_trainer_registration_capacity() FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.require_active_trainer(uuid) FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.create_trainer_session(uuid,uuid,date,time without time zone,text,integer,uuid) FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.materialize_trainer_series(uuid,uuid,date) FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_public_sessions(text,date,date,integer) FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_book_session(text,uuid,text,text,text) FROM PUBLIC, anon, authenticated, authenticator, service_role;
REVOKE ALL ON FUNCTION public.trainer_cancel_registration(text,text) FROM PUBLIC, anon, authenticated, authenticator, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_create_session(uuid,date,time without time zone,text,integer) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_list_sessions(date,date) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_list_registrations(uuid) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_create_series(uuid,smallint,date,date,time without time zone,text,integer) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_extend_series(uuid,date) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_cancel_series(uuid) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_set_capacity(uuid,integer) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_reschedule_session(uuid,date,time without time zone) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_cancel_session(uuid) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_complete_session(uuid) FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.trainer_owner_set_registration_status(uuid,text) FROM PUBLIC, anon, booking_api, service_role;

GRANT EXECUTE ON FUNCTION phase2_private.guard_trainer_session_capacity() TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.guard_trainer_registration_capacity() TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.require_active_trainer(uuid) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.create_trainer_session(uuid,uuid,date,time without time zone,text,integer,uuid) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.materialize_trainer_series(uuid,uuid,date) TO booking_executor;
GRANT EXECUTE ON FUNCTION public.trainer_public_sessions(text,date,date,integer) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_book_session(text,uuid,text,text,text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.trainer_cancel_registration(text,text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.trainer_owner_create_session(uuid,date,time without time zone,text,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_list_sessions(date,date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_list_registrations(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_create_series(uuid,smallint,date,date,time without time zone,text,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_extend_series(uuid,date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_cancel_series(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_set_capacity(uuid,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_reschedule_session(uuid,date,time without time zone) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_cancel_session(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_complete_session(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.trainer_owner_set_registration_status(uuid,text) TO authenticated;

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
    RAISE EXCEPTION 'Trainer migration left temporary executor privileges';
  END IF;
  IF has_table_privilege('anon', 'public.trainer_sessions', 'SELECT,INSERT,UPDATE,DELETE')
     OR has_table_privilege('authenticated', 'public.trainer_sessions', 'SELECT,INSERT,UPDATE,DELETE')
     OR has_table_privilege('booking_api', 'public.trainer_registrations', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_any_column_privilege('anon', 'public.trainer_registrations', 'SELECT,INSERT,UPDATE,REFERENCES')
      OR has_any_column_privilege('authenticated', 'public.trainer_registrations', 'SELECT,INSERT,UPDATE,REFERENCES')
      OR has_any_column_privilege('booking_api', 'public.trainer_registrations', 'SELECT,INSERT,UPDATE,REFERENCES')
      OR has_table_privilege('service_role', 'public.trainer_registrations', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_any_column_privilege('service_role', 'public.trainer_registrations', 'SELECT,INSERT,UPDATE,REFERENCES')
      OR has_table_privilege('anon', 'phase2_private.trainer_registration_tokens', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_table_privilege('authenticated', 'phase2_private.trainer_registration_tokens', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_table_privilege('booking_api', 'phase2_private.trainer_registration_tokens', 'SELECT,INSERT,UPDATE,DELETE')
      OR has_table_privilege('service_role', 'phase2_private.trainer_registration_tokens', 'SELECT,INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'Trainer table privileges are broader than the trusted RPC boundary';
  END IF;
  IF NOT has_function_privilege('anon', 'public.trainer_public_sessions(text,date,date,integer)', 'EXECUTE')
     OR NOT has_function_privilege('booking_api', 'public.trainer_book_session(text,uuid,text,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('booking_api', 'public.trainer_cancel_registration(text,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.trainer_book_session(text,uuid,text,text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.trainer_book_session(text,uuid,text,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.trainer_owner_set_capacity(uuid,integer)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.trainer_owner_list_registrations(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.trainer_owner_cancel_series(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.trainer_owner_set_capacity(uuid,integer)', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.trainer_owner_list_registrations(uuid)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.trainer_owner_list_registrations(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Trainer RPC grants are broader or narrower than expected';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    WHERE p.oid IN (
      'public.trainer_public_sessions(text,date,date,integer)'::regprocedure,
      'public.trainer_book_session(text,uuid,text,text,text)'::regprocedure,
      'public.trainer_cancel_registration(text,text)'::regprocedure,
      'public.trainer_owner_create_session(uuid,date,time without time zone,text,integer)'::regprocedure,
      'public.trainer_owner_create_series(uuid,smallint,date,date,time without time zone,text,integer)'::regprocedure,
      'public.trainer_owner_extend_series(uuid,date)'::regprocedure,
      'public.trainer_owner_cancel_series(uuid)'::regprocedure,
      'public.trainer_owner_set_capacity(uuid,integer)'::regprocedure,
      'public.trainer_owner_reschedule_session(uuid,date,time without time zone)'::regprocedure,
      'public.trainer_owner_cancel_session(uuid)'::regprocedure,
      'public.trainer_owner_complete_session(uuid)'::regprocedure,
      'public.trainer_owner_set_registration_status(uuid,text)'::regprocedure,
      'public.trainer_owner_list_sessions(date,date)'::regprocedure,
      'public.trainer_owner_list_registrations(uuid)'::regprocedure
    )
      AND (p.proowner <> 'booking_executor'::regrole
        OR NOT p.prosecdef
        OR NOT (p.proconfig @> ARRAY['search_path=pg_catalog']))
  ) THEN
    RAISE EXCEPTION 'Trainer RPC owner or fixed search_path is unexpected';
  END IF;
  IF (SELECT count(*) FROM pg_catalog.pg_trigger
      WHERE tgname IN (
        'phase2b_pilot_write_gate_trainer_series',
        'phase2b_pilot_write_gate_trainer_sessions',
        'phase2b_pilot_write_gate_trainer_registrations',
        'phase2b_pilot_write_gate_trainer_tokens'
      ) AND NOT tgisinternal AND tgenabled = 'O') <> 4 THEN
    RAISE EXCEPTION 'Trainer write gate triggers are missing or disabled';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;
