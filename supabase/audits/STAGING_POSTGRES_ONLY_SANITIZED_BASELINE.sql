--
-- PostgreSQL database dump
--

\restrict 01bbv1O1CldyuQgt52HF17J0eHmre6TVw3uoj0R1W8PRN3MoSDORbjHfKBmv4XH

-- Dumped from database version 17.6
-- Dumped by pg_dump version 17.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: phase2_private; Type: SCHEMA; Schema: -; Owner: postgres
--

-- postgres-only restore: phase2_private is precreated by the restore wrapper.
ALTER SCHEMA phase2_private OWNER TO postgres;

--
-- Name: create_appointment(uuid, uuid, date, time without time zone, text, text, uuid, text); Type: FUNCTION; Schema: phase2_private; Owner: booking_executor
--

CREATE FUNCTION phase2_private.create_appointment(p_profile_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_customer_id uuid DEFAULT NULL::uuid, p_cancellation_token_hash text DEFAULT NULL::text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  v_check record;
  v_customer_id uuid;
  v_local_label timestamp without time zone;
  v_resolution_count bigint;
  v_resolved_start timestamptz;
  v_appointment_id uuid;
BEGIN
  BEGIN
    IF NOT phase2_private.pilot_writes_enabled() THEN
      RETURN 'PILOT_CLOSED';
    END IF;
    IF p_customer_name IS NULL OR pg_catalog.length(pg_catalog.btrim(p_customer_name)) = 0 THEN
      RETURN 'INVALID_CUSTOMER';
    END IF;
    -- This is a format guard only. Israeli mobile type/validity must be checked
    -- by the trusted pinned libphonenumber server boundary before this function.
    IF p_normalized_phone IS NULL OR p_normalized_phone !~ '^\+9725[0-9]{8}$' THEN
      RETURN 'INVALID_PHONE';
    END IF;
    IF p_cancellation_token_hash IS NULL
       OR p_cancellation_token_hash !~ '^[0-9a-f]{64}$' THEN
      RETURN 'INVALID_CUSTOMER';
    END IF;
    IF p_local_date IS NULL OR NOT isfinite(p_local_date) THEN
      RETURN 'INVALID_LOCAL_DATE';
    END IF;
    IF p_local_start IS NULL OR p_local_start >= time '24:00' THEN
      RETURN 'INVALID_START';
    END IF;

    IF NOT phase2_private.lock_profile_by_id(p_profile_id) THEN
      RETURN 'BUSINESS_NOT_FOUND';
    END IF;

    IF phase2_private.lock_service_rows(p_profile_id, ARRAY[p_service_id]) <> 1 THEN
      RETURN 'SERVICE_NOT_FOUND';
    END IF;

    v_local_label := p_local_date + p_local_start;
    SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
    INTO v_resolution_count, v_resolved_start
    FROM phase2_private.resolve_jerusalem_label(v_local_label) AS r;
    IF v_resolution_count <> 1 THEN
      RETURN 'INVALID_START';
    END IF;

    SELECT * INTO v_check
    FROM phase2_private.validate_slot(p_profile_id, p_service_id, v_resolved_start, NULL);
    IF v_check.result_code <> 'OK' THEN
      RETURN v_check.result_code;
    END IF;

    IF p_customer_id IS NULL THEN
      INSERT INTO public.customers (profile_id, name, normalized_phone)
      VALUES (p_profile_id, pg_catalog.btrim(p_customer_name), p_normalized_phone)
      ON CONFLICT (profile_id, normalized_phone) DO NOTHING
      RETURNING id INTO v_customer_id;

      IF v_customer_id IS NULL THEN
        v_customer_id := phase2_private.lock_customer(
          p_profile_id, p_normalized_phone, NULL
        );
      END IF;
    ELSE
      v_customer_id := phase2_private.lock_customer(
        p_profile_id, p_normalized_phone, p_customer_id
      );
      IF v_customer_id IS NULL THEN
        RETURN 'INVALID_CUSTOMER';
      END IF;
    END IF;

    IF v_customer_id IS NULL THEN
      RETURN 'INTERNAL_ERROR';
    END IF;

    INSERT INTO public.appointments (
      id, profile_id, service_id, customer_id, customer_name, customer_phone,
      start_time, end_time, status, duration_minutes_snapshot, price_snapshot
    ) VALUES (
      pg_catalog.gen_random_uuid(), p_profile_id, p_service_id, v_customer_id,
      pg_catalog.btrim(p_customer_name), p_normalized_phone,
      v_resolved_start, v_check.validated_end_at, 'scheduled',
      v_check.validated_duration, v_check.validated_price
    ) RETURNING id INTO v_appointment_id;

    INSERT INTO phase2_private.appointment_cancellation_tokens
      (appointment_id, token_hash, expires_at)
    VALUES (v_appointment_id, p_cancellation_token_hash,
      v_check.validated_end_at + interval '30 days');

    RETURN 'BOOKED';
  EXCEPTION
    WHEN exclusion_violation THEN
      RETURN 'SLOT_CONFLICT';
    WHEN deadlock_detected THEN
      -- Concurrent exclusion checks can deadlock on the other transaction's uncommitted interval.
      RETURN 'SLOT_CONFLICT';
    WHEN OTHERS THEN
      -- Never return SQLERRM/DETAIL to a public or server caller.
      RETURN 'INTERNAL_ERROR';
  END;
END;
$_$;


ALTER FUNCTION phase2_private.create_appointment(p_profile_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_customer_id uuid, p_cancellation_token_hash text) OWNER TO booking_executor;

--
-- Name: guard_pilot_writes(); Type: FUNCTION; Schema: phase2_private; Owner: booking_executor
--

CREATE FUNCTION phase2_private.guard_pilot_writes() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RAISE EXCEPTION USING ERRCODE='55000',
      MESSAGE='Pilot writes are temporarily disabled';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;


ALTER FUNCTION phase2_private.guard_pilot_writes() OWNER TO booking_executor;

--
-- Name: lock_customer(uuid, text, uuid); Type: FUNCTION; Schema: phase2_private; Owner: postgres
--

CREATE FUNCTION phase2_private.lock_customer(p_profile_id uuid, p_normalized_phone text, p_customer_id uuid DEFAULT NULL::uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_customer_id uuid;
BEGIN
  SELECT c.id INTO v_customer_id
  FROM public.customers AS c
  WHERE c.profile_id=p_profile_id
    AND c.normalized_phone=p_normalized_phone
    AND (p_customer_id IS NULL OR c.id=p_customer_id)
  FOR UPDATE;
  RETURN v_customer_id;
END;
$$;


ALTER FUNCTION phase2_private.lock_customer(p_profile_id uuid, p_normalized_phone text, p_customer_id uuid) OWNER TO postgres;

--
-- Name: lock_profile_by_id(uuid); Type: FUNCTION; Schema: phase2_private; Owner: postgres
--

CREATE FUNCTION phase2_private.lock_profile_by_id(p_profile_id uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  PERFORM 1 FROM public.profiles AS p
  WHERE p.id=p_profile_id
  FOR SHARE;
  RETURN FOUND;
END;
$$;


ALTER FUNCTION phase2_private.lock_profile_by_id(p_profile_id uuid) OWNER TO postgres;

--
-- Name: lock_profile_by_slug(text); Type: FUNCTION; Schema: phase2_private; Owner: postgres
--

CREATE FUNCTION phase2_private.lock_profile_by_slug(p_slug text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_profile_id uuid;
BEGIN
  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.slug=p_slug
  FOR SHARE;
  RETURN v_profile_id;
END;
$$;


ALTER FUNCTION phase2_private.lock_profile_by_slug(p_slug text) OWNER TO postgres;

--
-- Name: lock_service_rows(uuid, uuid[]); Type: FUNCTION; Schema: phase2_private; Owner: postgres
--

CREATE FUNCTION phase2_private.lock_service_rows(p_profile_id uuid, p_service_ids uuid[]) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_service_id uuid;
  v_locked_count integer := 0;
BEGIN
  FOR v_service_id IN
    SELECT s.id
    FROM public.services AS s
    WHERE s.profile_id=p_profile_id AND s.id=ANY(p_service_ids)
    ORDER BY s.id
    FOR SHARE OF s
  LOOP
    v_locked_count := v_locked_count + 1;
  END LOOP;
  RETURN v_locked_count;
END;
$$;


ALTER FUNCTION phase2_private.lock_service_rows(p_profile_id uuid, p_service_ids uuid[]) OWNER TO postgres;

--
-- Name: pilot_writes_enabled(); Type: FUNCTION; Schema: phase2_private; Owner: booking_executor
--

CREATE FUNCTION phase2_private.pilot_writes_enabled() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT COALESCE((SELECT control.writes_enabled
                   FROM phase2_private.pilot_control AS control
                   WHERE control.singleton), false)
$$;


ALTER FUNCTION phase2_private.pilot_writes_enabled() OWNER TO booking_executor;

--
-- Name: resolve_jerusalem_label(timestamp without time zone); Type: FUNCTION; Schema: phase2_private; Owner: booking_executor
--

CREATE FUNCTION phase2_private.resolve_jerusalem_label(p_local_label timestamp without time zone) RETURNS TABLE(candidate_instant timestamp with time zone)
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  WITH anchor AS (
    SELECT p_local_label AT TIME ZONE 'UTC' AS utc_anchor
  ), probes AS (
    SELECT sample.probe_instant
    FROM anchor
    CROSS JOIN LATERAL pg_catalog.generate_series(
      anchor.utc_anchor - interval '48 hours',
      anchor.utc_anchor + interval '48 hours',
      interval '15 minutes'
    ) AS sample(probe_instant)
  ), observed_offsets AS (
    SELECT DISTINCT
      (probe_instant AT TIME ZONE 'Asia/Jerusalem')
        - (probe_instant AT TIME ZONE 'UTC') AS offset_interval
    FROM probes
  ), candidates AS (
    SELECT (p_local_label - offset_interval) AT TIME ZONE 'UTC' AS instant
    FROM observed_offsets
  )
  SELECT DISTINCT instant
  FROM candidates
  WHERE instant AT TIME ZONE 'Asia/Jerusalem' = p_local_label
$$;


ALTER FUNCTION phase2_private.resolve_jerusalem_label(p_local_label timestamp without time zone) OWNER TO booking_executor;

--
-- Name: resolve_opening_window(uuid, date); Type: FUNCTION; Schema: phase2_private; Owner: booking_executor
--

CREATE FUNCTION phase2_private.resolve_opening_window(p_profile_id uuid, p_local_date date) RETURNS TABLE(result_code text, opening_local timestamp without time zone, closing_local timestamp without time zone, opening_instant timestamp with time zone, closing_instant timestamp with time zone, slot_interval integer)
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  v_weekly_hours jsonb;
  v_day jsonb;
  v_open_text text;
  v_close_text text;
  v_open_local timestamp without time zone;
  v_close_local timestamp without time zone;
  v_open_count bigint;
  v_close_count bigint;
  v_open_instant timestamptz;
  v_close_instant timestamptz;
  v_slot_interval integer;
BEGIN
  IF p_local_date IS NULL OR NOT isfinite(p_local_date) THEN
    RETURN QUERY SELECT 'INVALID_LOCAL_DATE'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  SELECT p.weekly_hours, p.slot_interval_minutes
  INTO v_weekly_hours, v_slot_interval
  FROM public.profiles AS p
  WHERE p.id = p_profile_id;
  IF NOT FOUND THEN
    RETURN QUERY SELECT 'BUSINESS_NOT_FOUND'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  IF v_weekly_hours IS NULL OR v_weekly_hours = 'null'::jsonb
     OR pg_catalog.jsonb_typeof(v_weekly_hours) <> 'object'
     OR NOT public.phase2a_weekly_hours_valid(v_weekly_hours)
     OR v_slot_interval NOT IN (10,15,20,30) THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  v_day := v_weekly_hours -> extract(dow FROM p_local_date)::integer::text;
  IF v_day IS NULL OR v_day = 'null'::jsonb THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;
  IF pg_catalog.jsonb_typeof(v_day) IS DISTINCT FROM 'object'
     OR pg_catalog.jsonb_typeof(v_day -> 'is_open') IS DISTINCT FROM 'boolean' THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;
  IF v_day -> 'is_open' IS DISTINCT FROM 'true'::jsonb THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  v_open_text := v_day ->> 'start';
  v_close_text := v_day ->> 'end';
  IF v_open_text IS NULL OR v_close_text IS NULL
     OR v_open_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR v_close_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     OR v_open_text >= v_close_text THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  v_open_local := p_local_date + v_open_text::time;
  v_close_local := p_local_date + v_close_text::time;
  SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
  INTO v_open_count, v_open_instant
  FROM phase2_private.resolve_jerusalem_label(v_open_local) AS r;
  SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
  INTO v_close_count, v_close_instant
  FROM phase2_private.resolve_jerusalem_label(v_close_local) AS r;

  -- Ambiguous/nonexistent opening or closing labels close this window entirely.
  IF v_open_count <> 1 OR v_close_count <> 1
     OR v_open_instant IS NULL OR v_close_instant IS NULL
     OR v_close_instant <= v_open_instant THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text,
      NULL::timestamp, NULL::timestamp, NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'OK'::text, v_open_local, v_close_local,
    v_open_instant, v_close_instant, v_slot_interval;
END;
$_$;


ALTER FUNCTION phase2_private.resolve_opening_window(p_profile_id uuid, p_local_date date) OWNER TO booking_executor;

--
-- Name: validate_slot(uuid, uuid, timestamp with time zone, uuid); Type: FUNCTION; Schema: phase2_private; Owner: booking_executor
--

CREATE FUNCTION phase2_private.validate_slot(p_profile_id uuid, p_service_id uuid, p_start_at timestamp with time zone, p_ignore_appointment_id uuid) RETURNS TABLE(result_code text, validated_end_at timestamp with time zone, validated_duration integer, validated_price numeric)
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_duration integer;
  v_price numeric;
  v_active boolean;
  v_local_start timestamp without time zone;
  v_window record;
  v_start_count bigint;
  v_resolved_start timestamptz;
  v_delta_seconds bigint;
  v_end_at timestamptz;
  v_conflict boolean;
BEGIN
    IF p_profile_id IS NULL OR p_service_id IS NULL OR p_start_at IS NULL
      OR NOT isfinite(p_start_at) THEN
    RETURN QUERY SELECT 'INVALID_START'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  SELECT s.duration_minutes, s.price, s.is_active
  INTO v_duration, v_price, v_active
  FROM public.services AS s
  WHERE s.id = p_service_id AND s.profile_id = p_profile_id;
  IF NOT FOUND THEN
    RETURN QUERY SELECT 'SERVICE_NOT_FOUND'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;
  IF NOT v_active THEN
    RETURN QUERY SELECT 'SERVICE_INACTIVE'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;
    IF v_duration IS NULL OR v_duration <= 0 OR v_price IS NULL OR v_price < 0
      OR v_price = 'NaN'::numeric
      OR v_price = 'Infinity'::numeric
      OR v_price = '-Infinity'::numeric THEN
    RETURN QUERY SELECT 'SERVICE_NOT_FOUND'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  v_local_start := p_start_at AT TIME ZONE 'Asia/Jerusalem';
  IF v_local_start <> pg_catalog.date_trunc('minute', v_local_start) THEN
    RETURN QUERY SELECT 'INVALID_START'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  SELECT * INTO v_window
  FROM phase2_private.resolve_opening_window(p_profile_id, v_local_start::date);
  IF v_window.result_code <> 'OK' THEN
    RETURN QUERY SELECT v_window.result_code, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;
  IF v_local_start < v_window.opening_local OR v_local_start >= v_window.closing_local THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
  INTO v_start_count, v_resolved_start
  FROM phase2_private.resolve_jerusalem_label(v_local_start) AS r;
  IF v_start_count <> 1 OR v_resolved_start IS DISTINCT FROM p_start_at THEN
    RETURN QUERY SELECT 'INVALID_START'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  v_delta_seconds := extract(epoch FROM (v_local_start - v_window.opening_local))::bigint;
  IF v_delta_seconds < 0
     OR pg_catalog.mod(v_delta_seconds, v_window.slot_interval::bigint * 60) <> 0 THEN
    RETURN QUERY SELECT 'OFF_GRID'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  -- Recheck database time after business/service locks have been acquired.
  IF p_start_at <= pg_catalog.clock_timestamp() THEN
    RETURN QUERY SELECT 'PAST_APPOINTMENT'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  v_end_at := p_start_at + pg_catalog.make_interval(mins => v_duration);
  IF v_end_at > v_window.closing_instant THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.appointments AS a
    WHERE a.profile_id = p_profile_id
      AND a.status <> 'cancelled'
      AND (p_ignore_appointment_id IS NULL OR a.id <> p_ignore_appointment_id)
      AND pg_catalog.tstzrange(a.start_time, a.end_time, '[)')
          && pg_catalog.tstzrange(p_start_at, v_end_at, '[)')
  ) INTO v_conflict;
  IF v_conflict THEN
    RETURN QUERY SELECT 'SLOT_CONFLICT'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'OK'::text, v_end_at, v_duration, v_price;
END;
$$;


ALTER FUNCTION phase2_private.validate_slot(p_profile_id uuid, p_service_id uuid, p_start_at timestamp with time zone, p_ignore_appointment_id uuid) OWNER TO booking_executor;

--
-- Name: booking_create(text, uuid, date, time without time zone, text, text, text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.booking_create(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_profile_id uuid;
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug) = '' THEN
    RETURN 'BUSINESS_NOT_FOUND';
  END IF;

  -- Resolve and lock the business by slug; if the slug changed while waiting,
  -- the locked lookup returns no row. The shared primitive then locks service.
  v_profile_id := phase2_private.lock_profile_by_slug(p_slug);
  IF v_profile_id IS NULL THEN
    RETURN 'BUSINESS_NOT_FOUND';
  END IF;

  RETURN phase2_private.create_appointment(
    v_profile_id, p_service_id, p_local_date, p_local_start, p_customer_name,
    p_normalized_phone, NULL, p_cancellation_token_hash
  );
EXCEPTION WHEN OTHERS THEN
  RETURN 'INTERNAL_ERROR';
END;
$$;


ALTER FUNCTION public.booking_create(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) OWNER TO booking_executor;

--
-- Name: booking_create_with_customer_hub(text, uuid, date, time without time zone, text, text, text, text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.booking_create_with_customer_hub(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text, p_customer_hub_token_hash text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  v_result text;
  v_profile_id uuid;
  v_customer_id uuid;
BEGIN
  BEGIN
    IF p_customer_hub_token_hash IS NULL
       OR p_customer_hub_token_hash !~ '^[0-9a-f]{64}$' THEN
      RETURN 'INVALID_CUSTOMER';
    END IF;

    v_result := public.booking_create(
      p_slug, p_service_id, p_local_date, p_local_start, p_customer_name,
      p_normalized_phone, p_cancellation_token_hash
    );
    IF v_result <> 'BOOKED' THEN
      RETURN v_result;
    END IF;

    SELECT a.profile_id, a.customer_id
    INTO v_profile_id, v_customer_id
    FROM phase2_private.appointment_cancellation_tokens AS cancellation_token
    JOIN public.appointments AS a ON a.id=cancellation_token.appointment_id
    WHERE cancellation_token.token_hash=p_cancellation_token_hash
      AND cancellation_token.expires_at > pg_catalog.clock_timestamp()
      AND a.customer_id IS NOT NULL;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Booked appointment customer was not resolved';
    END IF;

    INSERT INTO phase2_private.customer_hub_access_tokens
      (token_hash, profile_id, customer_id, expires_at)
    VALUES (
      p_customer_hub_token_hash,
      v_profile_id,
      v_customer_id,
      pg_catalog.clock_timestamp() + interval '365 days'
    );
    RETURN 'BOOKED';
  EXCEPTION WHEN OTHERS THEN
    RETURN 'INTERNAL_ERROR';
  END;
END;
$_$;


ALTER FUNCTION public.booking_create_with_customer_hub(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text, p_customer_hub_token_hash text) OWNER TO booking_executor;

--
-- Name: consume_booking_rate_limit(text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.consume_booking_rate_limit(p_bucket_hash text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_attempt_count integer;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RETURN 'PILOT_CLOSED';
  END IF;
  IF p_bucket_hash IS NULL OR p_bucket_hash !~ '^[0-9a-f]{64}$' THEN
    RETURN 'RATE_LIMITED';
  END IF;

  INSERT INTO phase2_private.booking_rate_limits AS bucket
    (bucket_hash, window_started_at, attempt_count)
  VALUES (p_bucket_hash, pg_catalog.date_trunc('minute', v_now), 1)
  ON CONFLICT (bucket_hash) DO UPDATE SET
    attempt_count = CASE
      WHEN EXCLUDED.window_started_at > bucket.window_started_at THEN 1
      ELSE bucket.attempt_count + 1
    END,
    window_started_at = CASE
      WHEN EXCLUDED.window_started_at > bucket.window_started_at THEN EXCLUDED.window_started_at
      ELSE bucket.window_started_at
    END
  RETURNING attempt_count INTO v_attempt_count;

  IF pg_catalog.random() < 0.02 THEN
    DELETE FROM phase2_private.booking_rate_limits
    WHERE window_started_at < v_now - interval '10 minutes';
    DELETE FROM phase2_private.appointment_cancellation_tokens
    WHERE expires_at <= v_now;
  END IF;

  IF v_attempt_count > 5 THEN
    RETURN 'RATE_LIMITED';
  END IF;
  RETURN 'ALLOWED';
END;
$_$;


ALTER FUNCTION public.consume_booking_rate_limit(p_bucket_hash text) OWNER TO booking_executor;

--
-- Name: customer_appointment_management(text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.customer_appointment_management(p_token_hash text) RETURNS TABLE(business_name text, service_name text, start_time timestamp with time zone, end_time timestamp with time zone, status text, cancellation_notice_hours integer, cancellation_deadline timestamp with time zone, can_cancel boolean)
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT p.business_name, s.name, a.start_time, a.end_time, a.status,
         p.cancellation_notice_hours,
         a.start_time - pg_catalog.make_interval(hours => p.cancellation_notice_hours),
         a.status='scheduled'
           AND pg_catalog.clock_timestamp() <=
             a.start_time - pg_catalog.make_interval(hours => p.cancellation_notice_hours)
  FROM phase2_private.appointment_cancellation_tokens AS token
  JOIN public.appointments AS a ON a.id=token.appointment_id
  JOIN public.profiles AS p ON p.id=a.profile_id
  JOIN public.services AS s ON s.id=a.service_id AND s.profile_id=a.profile_id
  WHERE token.token_hash=p_token_hash
    AND p_token_hash ~ '^[0-9a-f]{64}$'
    AND token.expires_at > pg_catalog.clock_timestamp()
$_$;


ALTER FUNCTION public.customer_appointment_management(p_token_hash text) OWNER TO booking_executor;

--
-- Name: customer_cancel_appointment(text, text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.customer_cancel_appointment(p_token_hash text, p_reason text DEFAULT NULL::text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  v_profile_id uuid;
  v_appointment_id uuid;
  v_start_time timestamptz;
  v_status text;
  v_notice_hours integer;
  v_now timestamptz;
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RETURN 'PILOT_CLOSED';
  END IF;
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$'
     OR pg_catalog.length(pg_catalog.btrim(COALESCE(p_reason,''))) > 500 THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;

  SELECT a.profile_id INTO v_profile_id
  FROM phase2_private.appointment_cancellation_tokens AS token
  JOIN public.appointments AS a ON a.id=token.appointment_id
  WHERE token.token_hash=p_token_hash
    AND token.expires_at > pg_catalog.clock_timestamp();
  IF NOT FOUND OR NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;

  SELECT a.id, a.start_time, a.status, p.cancellation_notice_hours
  INTO v_appointment_id, v_start_time, v_status, v_notice_hours
  FROM phase2_private.appointment_cancellation_tokens AS token
  JOIN public.appointments AS a ON a.id=token.appointment_id
  JOIN public.profiles AS p ON p.id=a.profile_id
  WHERE token.token_hash=p_token_hash
    AND token.expires_at > pg_catalog.clock_timestamp()
    AND a.profile_id=v_profile_id
  FOR UPDATE OF a;
  IF NOT FOUND OR v_status <> 'scheduled' THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;

  v_now := pg_catalog.clock_timestamp();
  IF v_start_time < v_now + pg_catalog.make_interval(hours => v_notice_hours) THEN
    RETURN 'CANCELLATION_WINDOW_CLOSED';
  END IF;

  UPDATE public.appointments AS a
  SET status='cancelled',
      cancelled_at=v_now,
      cancelled_by='customer',
      cancellation_reason=NULLIF(pg_catalog.btrim(p_reason), '')
  WHERE a.id=v_appointment_id
    AND a.profile_id=v_profile_id
    AND a.status='scheduled';
  IF NOT FOUND THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;
  DELETE FROM phase2_private.appointment_cancellation_tokens
  WHERE appointment_id=v_appointment_id;
  RETURN 'CANCELLED';
EXCEPTION WHEN OTHERS THEN
  RETURN 'INTERNAL_ERROR';
END;
$_$;


ALTER FUNCTION public.customer_cancel_appointment(p_token_hash text, p_reason text) OWNER TO booking_executor;

--
-- Name: customer_hub_appointments(text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.customer_hub_appointments(p_token_hash text) RETURNS TABLE(appointment_id uuid, business_name text, service_name text, start_time timestamp with time zone, end_time timestamp with time zone, status text, cancellation_notice_hours integer, cancellation_deadline timestamp with time zone, can_cancel boolean, customer_information text, address text, city text)
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT a.id, p.business_name, s.name, a.start_time, a.end_time, a.status,
         p.cancellation_notice_hours,
         a.start_time - pg_catalog.make_interval(hours => p.cancellation_notice_hours),
         a.status='scheduled'
           AND pg_catalog.clock_timestamp() <=
             a.start_time - pg_catalog.make_interval(hours => p.cancellation_notice_hours),
         p.customer_information,
         p.address,
         p.city
  FROM phase2_private.customer_hub_access_tokens AS hub_token
  JOIN public.appointments AS a
    ON a.profile_id=hub_token.profile_id AND a.customer_id=hub_token.customer_id
  JOIN public.profiles AS p ON p.id=a.profile_id
  JOIN public.services AS s ON s.id=a.service_id AND s.profile_id=a.profile_id
  WHERE hub_token.token_hash=p_token_hash
    AND p_token_hash ~ '^[0-9a-f]{64}$'
    AND hub_token.expires_at > pg_catalog.clock_timestamp()
  ORDER BY a.start_time DESC
$_$;


ALTER FUNCTION public.customer_hub_appointments(p_token_hash text) OWNER TO booking_executor;

--
-- Name: customer_hub_cancel_appointment(text, uuid, text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.customer_hub_cancel_appointment(p_token_hash text, p_appointment_id uuid, p_reason text DEFAULT NULL::text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  v_cancellation_token_hash text;
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$'
     OR p_appointment_id IS NULL
     OR pg_catalog.length(pg_catalog.btrim(COALESCE(p_reason, ''))) > 500 THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;

  SELECT cancellation_token.token_hash
  INTO v_cancellation_token_hash
  FROM phase2_private.customer_hub_access_tokens AS hub_token
  JOIN public.appointments AS a
    ON a.profile_id=hub_token.profile_id AND a.customer_id=hub_token.customer_id
  JOIN phase2_private.appointment_cancellation_tokens AS cancellation_token
    ON cancellation_token.appointment_id=a.id
  WHERE hub_token.token_hash=p_token_hash
    AND hub_token.expires_at > pg_catalog.clock_timestamp()
    AND a.id=p_appointment_id
    AND cancellation_token.expires_at > pg_catalog.clock_timestamp();
  IF NOT FOUND THEN
    RETURN 'CANCELLATION_UNAVAILABLE';
  END IF;

  RETURN public.customer_cancel_appointment(
    v_cancellation_token_hash,
    NULLIF(pg_catalog.btrim(COALESCE(p_reason, '')), '')
  );
EXCEPTION WHEN OTHERS THEN
  RETURN 'CANCELLATION_UNAVAILABLE';
END;
$_$;


ALTER FUNCTION public.customer_hub_cancel_appointment(p_token_hash text, p_appointment_id uuid, p_reason text) OWNER TO booking_executor;

--
-- Name: owner_create_appointment(uuid, date, time without time zone, text, text, text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.owner_create_appointment(p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_profile_id uuid := auth.uid();
BEGIN
  IF v_profile_id IS NULL THEN
    RETURN 'UNAUTHORIZED';
  END IF;

  RETURN phase2_private.create_appointment(
    v_profile_id, p_service_id, p_local_date, p_local_start,
    p_customer_name, p_normalized_phone, NULL, p_cancellation_token_hash
  );
EXCEPTION WHEN OTHERS THEN
  RETURN 'INTERNAL_ERROR';
END;
$$;


ALTER FUNCTION public.owner_create_appointment(p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) OWNER TO booking_executor;

--
-- Name: owner_reschedule_appointment(uuid, uuid, date, time without time zone); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.owner_reschedule_appointment(p_appointment_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile_id uuid;
  v_initial_service_id uuid;
  v_locked_service_count integer := 0;
  v_current_service_id uuid;
  v_current_status text;
  v_check record;
  v_local_label timestamp without time zone;
  v_resolution_count bigint;
  v_resolved_start timestamptz;
BEGIN
  BEGIN
    IF NOT phase2_private.pilot_writes_enabled() THEN
      RETURN 'PILOT_CLOSED';
    END IF;
    IF v_uid IS NULL OR p_appointment_id IS NULL THEN
      RETURN 'UNAUTHORIZED';
    END IF;

    SELECT a.profile_id, a.service_id INTO v_profile_id, v_initial_service_id
    FROM public.appointments AS a
    WHERE a.id = p_appointment_id;
    IF NOT FOUND OR v_profile_id <> v_uid THEN
      RETURN 'UNAUTHORIZED';
    END IF;

    IF NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
      RETURN 'UNAUTHORIZED';
    END IF;

    -- If the service changes, lock both old and requested services in UUID order.
    v_locked_service_count := phase2_private.lock_service_rows(
      v_profile_id, ARRAY[v_initial_service_id,p_service_id]
    );
    IF v_locked_service_count = 0 THEN
      RETURN 'SERVICE_NOT_FOUND';
    END IF;

    SELECT a.profile_id, a.service_id, a.status
    INTO v_profile_id, v_current_service_id, v_current_status
    FROM public.appointments AS a
    WHERE a.id = p_appointment_id
    FOR UPDATE;
    IF NOT FOUND OR v_profile_id <> v_uid THEN
      RETURN 'UNAUTHORIZED';
    END IF;
    IF v_current_service_id IS DISTINCT FROM v_initial_service_id THEN
      RETURN 'SLOT_CONFLICT';
    END IF;
    IF v_current_status <> 'scheduled' THEN
      RETURN 'INVALID_STATUS_TRANSITION';
    END IF;

    IF p_local_date IS NULL OR NOT isfinite(p_local_date) THEN
      RETURN 'INVALID_LOCAL_DATE';
    END IF;
    IF p_local_start IS NULL OR p_local_start >= time '24:00' THEN
      RETURN 'INVALID_START';
    END IF;
    v_local_label := p_local_date + p_local_start;
    SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
    INTO v_resolution_count, v_resolved_start
    FROM phase2_private.resolve_jerusalem_label(v_local_label) AS r;
    IF v_resolution_count <> 1 THEN
      RETURN 'INVALID_START';
    END IF;

    SELECT * INTO v_check
    FROM phase2_private.validate_slot(
      v_profile_id, p_service_id, v_resolved_start, p_appointment_id
    );
    IF v_check.result_code <> 'OK' THEN
      RETURN v_check.result_code;
    END IF;

    -- Rescheduling a different service snapshots that service's current price;
    -- a same-service move retains the current authoritative price snapshot.
    UPDATE public.appointments AS a
    SET service_id = p_service_id,
      start_time = v_resolved_start,
        end_time = v_check.validated_end_at,
        duration_minutes_snapshot = v_check.validated_duration,
        price_snapshot = CASE
          WHEN p_service_id IS DISTINCT FROM v_current_service_id
            THEN v_check.validated_price
          ELSE a.price_snapshot
        END
    WHERE a.id = p_appointment_id
      AND a.profile_id = v_uid
      AND a.status = 'scheduled';
    IF NOT FOUND THEN
      RETURN 'INVALID_STATUS_TRANSITION';
    END IF;
    UPDATE phase2_private.appointment_cancellation_tokens
    SET expires_at=v_check.validated_end_at + interval '30 days'
    WHERE appointment_id=p_appointment_id;
    RETURN 'RESCHEDULED';
  EXCEPTION
    WHEN exclusion_violation THEN RETURN 'SLOT_CONFLICT';
    WHEN OTHERS THEN RETURN 'INTERNAL_ERROR';
  END;
END;
$$;


ALTER FUNCTION public.owner_reschedule_appointment(p_appointment_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone) OWNER TO booking_executor;

--
-- Name: owner_transition_appointment(uuid, text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.owner_transition_appointment(p_appointment_id uuid, p_to_status text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  v_profile_id uuid;
  v_current_status text;
  v_uid uuid := auth.uid();
BEGIN
  BEGIN
    IF NOT phase2_private.pilot_writes_enabled() THEN
      RETURN 'PILOT_CLOSED';
    END IF;
    IF v_uid IS NULL OR p_appointment_id IS NULL THEN
      RETURN 'UNAUTHORIZED';
    END IF;
    IF p_to_status IS NULL OR p_to_status NOT IN ('completed','cancelled','no_show') THEN
      RETURN 'INVALID_STATUS_TRANSITION';
    END IF;

    SELECT a.profile_id INTO v_profile_id
    FROM public.appointments AS a
    WHERE a.id = p_appointment_id;
    IF NOT FOUND OR v_profile_id <> v_uid THEN
      RETURN 'UNAUTHORIZED';
    END IF;

    IF NOT phase2_private.lock_profile_by_id(v_profile_id) THEN
      RETURN 'UNAUTHORIZED';
    END IF;

    SELECT a.profile_id, a.status
    INTO v_profile_id, v_current_status
    FROM public.appointments AS a
    WHERE a.id = p_appointment_id
    FOR UPDATE;
    IF NOT FOUND OR v_profile_id <> v_uid THEN
      RETURN 'UNAUTHORIZED';
    END IF;
    IF v_current_status <> 'scheduled' THEN
      RETURN 'INVALID_STATUS_TRANSITION';
    END IF;

    UPDATE public.appointments AS a
    SET status = p_to_status,
      cancelled_at = CASE WHEN p_to_status='cancelled' THEN pg_catalog.clock_timestamp() ELSE NULL END,
      cancelled_by = CASE WHEN p_to_status='cancelled' THEN 'owner' ELSE NULL END,
      cancellation_reason = NULL
    WHERE a.id = p_appointment_id AND a.profile_id = v_uid AND a.status = 'scheduled';
    IF NOT FOUND THEN
      RETURN 'INVALID_STATUS_TRANSITION';
    END IF;
    DELETE FROM phase2_private.appointment_cancellation_tokens
    WHERE appointment_id=p_appointment_id;
    RETURN 'UPDATED';
  EXCEPTION
    WHEN exclusion_violation THEN RETURN 'SLOT_CONFLICT';
    WHEN OTHERS THEN RETURN 'INTERNAL_ERROR';
  END;
END;
$$;


ALTER FUNCTION public.owner_transition_appointment(p_appointment_id uuid, p_to_status text) OWNER TO booking_executor;

--
-- Name: phase2a_weekly_hours_valid(jsonb); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.phase2a_weekly_hours_valid(hours jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
  day_key text;
  day_value jsonb;
  opens text;
  closes text;
BEGIN
  IF hours IS NULL OR hours = 'null'::jsonb THEN RETURN true; END IF;
  IF jsonb_typeof(hours) <> 'object' THEN RETURN false; END IF;
  FOR day_key, day_value IN SELECT key, value FROM jsonb_each(hours) LOOP
    IF day_key !~ '^[0-6]$' THEN RETURN false; END IF;
    IF day_value = 'null'::jsonb THEN CONTINUE; END IF;
    IF jsonb_typeof(day_value) <> 'object' THEN RETURN false; END IF;
    IF jsonb_typeof(day_value->'is_open') IS DISTINCT FROM 'boolean' THEN RETURN false; END IF;
    opens := day_value->>'start';
    closes := day_value->>'end';
    IF day_value ? 'start' THEN
      IF jsonb_typeof(day_value->'start') IS DISTINCT FROM 'string'
         OR opens !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN RETURN false; END IF;
    END IF;
    IF day_value ? 'end' THEN
      IF jsonb_typeof(day_value->'end') IS DISTINCT FROM 'string'
         OR closes !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN RETURN false; END IF;
    END IF;
    IF day_value->'is_open' = 'true'::jsonb THEN
      IF opens IS NULL OR closes IS NULL OR opens >= closes THEN RETURN false; END IF;
    END IF;
  END LOOP;
  RETURN true;
END;
$_$;


ALTER FUNCTION public.phase2a_weekly_hours_valid(hours jsonb) OWNER TO postgres;

--
-- Name: public_available_slots(text, uuid, date); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.public_available_slots(p_slug text, p_service_id uuid, p_local_date date) RETURNS TABLE(start_at timestamp with time zone, local_label text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
  IF p_slug IS NULL OR p_service_id IS NULL OR p_local_date IS NULL THEN
    RETURN;
  END IF;
  IF p_local_date < (pg_catalog.clock_timestamp() AT TIME ZONE 'Asia/Jerusalem')::date THEN
    RETURN;
  END IF;

  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.slug = p_slug;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  SELECT s.duration_minutes, s.is_active INTO v_duration, v_active
  FROM public.services AS s
  WHERE s.id = p_service_id AND s.profile_id = v_profile_id;
  IF NOT FOUND OR NOT v_active OR v_duration IS NULL OR v_duration <= 0 THEN
    RETURN;
  END IF;

  SELECT * INTO v_window
  FROM phase2_private.resolve_opening_window(v_profile_id, p_local_date);
  IF v_window.result_code <> 'OK' THEN
    RETURN;
  END IF;

  v_local_candidate := v_window.opening_local;
  WHILE v_local_candidate < v_window.closing_local LOOP
    SELECT pg_catalog.count(*), pg_catalog.min(r.candidate_instant)
    INTO v_resolution_count, v_candidate_instant
    FROM phase2_private.resolve_jerusalem_label(v_local_candidate) AS r;

    IF v_resolution_count = 1 THEN
      SELECT * INTO v_check
      FROM phase2_private.validate_slot(
        v_profile_id, p_service_id, v_candidate_instant, NULL
      );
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
  -- No raw appointment/customer data or SQL error details leave availability.
  RETURN;
END;
$$;


ALTER FUNCTION public.public_available_slots(p_slug text, p_service_id uuid, p_local_date date) OWNER TO booking_executor;

--
-- Name: public_booking_catalog(text); Type: FUNCTION; Schema: public; Owner: booking_executor
--

CREATE FUNCTION public.public_booking_catalog(p_slug text) RETURNS TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug) = '' THEN RETURN; END IF;
  RETURN QUERY
  SELECT p.business_name, p.address, p.gallery_urls,
         s.id, s.name, s.duration_minutes, s.price,
         p.city, p.customer_information
  FROM public.profiles AS p
  JOIN public.services AS s ON s.profile_id = p.id AND s.is_active
  WHERE p.slug = p_slug
  ORDER BY s.name, s.id;
EXCEPTION WHEN OTHERS THEN RETURN;
END;
$$;


ALTER FUNCTION public.public_booking_catalog(p_slug text) OWNER TO booking_executor;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: appointment_cancellation_tokens; Type: TABLE; Schema: phase2_private; Owner: postgres
--

CREATE TABLE phase2_private.appointment_cancellation_tokens (
    appointment_id uuid NOT NULL,
    token_hash text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    CONSTRAINT appointment_cancellation_tokens_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
);


ALTER TABLE phase2_private.appointment_cancellation_tokens OWNER TO postgres;

--
-- Name: booking_rate_limits; Type: TABLE; Schema: phase2_private; Owner: postgres
--

CREATE TABLE phase2_private.booking_rate_limits (
    bucket_hash text NOT NULL,
    window_started_at timestamp with time zone NOT NULL,
    attempt_count integer NOT NULL,
    CONSTRAINT booking_rate_limits_attempt_count_check CHECK ((attempt_count > 0)),
    CONSTRAINT booking_rate_limits_bucket_hash_check CHECK ((bucket_hash ~ '^[0-9a-f]{64}$'::text))
);


ALTER TABLE phase2_private.booking_rate_limits OWNER TO postgres;

--
-- Name: customer_hub_access_tokens; Type: TABLE; Schema: phase2_private; Owner: postgres
--

CREATE TABLE phase2_private.customer_hub_access_tokens (
    token_hash text NOT NULL,
    profile_id uuid NOT NULL,
    customer_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    CONSTRAINT customer_hub_access_expiry_check CHECK ((expires_at > created_at)),
    CONSTRAINT customer_hub_access_tokens_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
);


ALTER TABLE phase2_private.customer_hub_access_tokens OWNER TO postgres;

--
-- Name: pilot_control; Type: TABLE; Schema: phase2_private; Owner: postgres
--

CREATE TABLE phase2_private.pilot_control (
    singleton boolean DEFAULT true NOT NULL,
    writes_enabled boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT pilot_control_singleton_check CHECK (singleton)
);


ALTER TABLE phase2_private.pilot_control OWNER TO postgres;

--
-- Name: appointments; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.appointments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    profile_id uuid NOT NULL,
    service_id uuid NOT NULL,
    customer_name text NOT NULL,
    customer_phone text NOT NULL,
    start_time timestamp with time zone NOT NULL,
    end_time timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()) NOT NULL,
    status text DEFAULT 'scheduled'::text NOT NULL,
    duration_minutes_snapshot integer NOT NULL,
    customer_id uuid,
    price_snapshot numeric,
    cancelled_at timestamp with time zone,
    cancelled_by text,
    cancellation_reason text,
    CONSTRAINT appointments_cancellation_actor_check CHECK (((cancelled_by IS NULL) OR (cancelled_by = ANY (ARRAY['customer'::text, 'owner'::text])))),
    CONSTRAINT appointments_cancellation_metadata_check CHECK ((((cancelled_at IS NULL) AND (cancelled_by IS NULL)) OR ((status = 'cancelled'::text) AND (cancelled_at IS NOT NULL) AND (cancelled_by IS NOT NULL)))),
    CONSTRAINT appointments_cancellation_reason_length_check CHECK (((cancellation_reason IS NULL) OR (length(cancellation_reason) <= 500))),
    CONSTRAINT appointments_cancellation_reason_scope_check CHECK (((cancellation_reason IS NULL) OR ((status = 'cancelled'::text) AND (cancelled_at IS NOT NULL) AND (cancelled_by IS NOT NULL)))),
    CONSTRAINT appointments_duration_integrity_check CHECK ((EXTRACT(epoch FROM (end_time - start_time)) = ((duration_minutes_snapshot)::numeric * (60)::numeric))),
    CONSTRAINT appointments_duration_snapshot_positive CHECK ((duration_minutes_snapshot > 0)),
    CONSTRAINT appointments_finite_times_check CHECK ((isfinite(start_time) AND isfinite(end_time))),
    CONSTRAINT appointments_positive_interval_check CHECK ((end_time > start_time)),
    CONSTRAINT appointments_price_snapshot_nonnegative CHECK (((price_snapshot IS NULL) OR ((price_snapshot >= (0)::numeric) AND (price_snapshot <> 'NaN'::numeric) AND (price_snapshot <> 'Infinity'::numeric) AND (price_snapshot <> '-Infinity'::numeric)))),
    CONSTRAINT appointments_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'completed'::text, 'cancelled'::text, 'no_show'::text])))
);


ALTER TABLE public.appointments OWNER TO postgres;

--
-- Name: customers; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.customers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    profile_id uuid NOT NULL,
    name text NOT NULL,
    normalized_phone text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT customers_name_check CHECK ((length(btrim(name)) > 0)),
    CONSTRAINT customers_normalized_phone_check CHECK ((normalized_phone ~ '^\+9725[0-9]{8}$'::text))
);


ALTER TABLE public.customers OWNER TO postgres;

--
-- Name: profiles; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.profiles (
    id uuid NOT NULL,
    business_name text NOT NULL,
    slug text NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()) NOT NULL,
    working_days integer[] DEFAULT ARRAY[0, 1, 2, 3, 4, 5],
    start_hour text DEFAULT '09:00'::text,
    end_hour text DEFAULT '17:00'::text,
    address text DEFAULT '׳”׳¨׳¦׳ 10, ׳×׳ ׳׳‘׳™׳‘'::text,
    instagram text DEFAULT 'barber_dani'::text,
    weekly_hours jsonb DEFAULT '{}'::jsonb,
    gallery_urls text[] DEFAULT ARRAY[]::text[],
    slot_interval_minutes integer DEFAULT 30 NOT NULL,
    cancellation_notice_hours integer DEFAULT 24 NOT NULL,
    city text,
    customer_information text,
    CONSTRAINT profiles_address_length CHECK ((char_length(address) <= 300)),
    CONSTRAINT profiles_cancellation_notice_hours_check CHECK (((cancellation_notice_hours >= 0) AND (cancellation_notice_hours <= 720))),
    CONSTRAINT profiles_city_length CHECK ((char_length(city) <= 100)),
    CONSTRAINT profiles_customer_information_length CHECK ((char_length(customer_information) <= 3000)),
    CONSTRAINT profiles_slot_interval_minutes_check CHECK ((slot_interval_minutes = ANY (ARRAY[10, 15, 20, 30]))),
    CONSTRAINT profiles_weekly_hours_check CHECK (public.phase2a_weekly_hours_valid(weekly_hours))
);


ALTER TABLE public.profiles OWNER TO postgres;

--
-- Name: services; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.services (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    profile_id uuid NOT NULL,
    name text NOT NULL,
    duration_minutes integer NOT NULL,
    price numeric NOT NULL,
    created_at timestamp with time zone DEFAULT timezone('utc'::text, now()) NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    CONSTRAINT services_duration_minutes_positive CHECK ((duration_minutes > 0)),
    CONSTRAINT services_price_finite_nonnegative CHECK (((price >= (0)::numeric) AND (price <> 'NaN'::numeric) AND (price <> 'Infinity'::numeric) AND (price <> '-Infinity'::numeric)))
);


ALTER TABLE public.services OWNER TO postgres;

--
-- Name: appointment_cancellation_tokens appointment_cancellation_tokens_pkey; Type: CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.appointment_cancellation_tokens
    ADD CONSTRAINT appointment_cancellation_tokens_pkey PRIMARY KEY (appointment_id);


--
-- Name: appointment_cancellation_tokens appointment_cancellation_tokens_token_hash_key; Type: CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.appointment_cancellation_tokens
    ADD CONSTRAINT appointment_cancellation_tokens_token_hash_key UNIQUE (token_hash);


--
-- Name: booking_rate_limits booking_rate_limits_pkey; Type: CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.booking_rate_limits
    ADD CONSTRAINT booking_rate_limits_pkey PRIMARY KEY (bucket_hash);


--
-- Name: customer_hub_access_tokens customer_hub_access_tokens_pkey; Type: CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.customer_hub_access_tokens
    ADD CONSTRAINT customer_hub_access_tokens_pkey PRIMARY KEY (token_hash);


--
-- Name: pilot_control pilot_control_pkey; Type: CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.pilot_control
    ADD CONSTRAINT pilot_control_pkey PRIMARY KEY (singleton);


--
-- Name: appointments appointments_no_overlap; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.appointments
    ADD CONSTRAINT appointments_no_overlap EXCLUDE USING gist (profile_id WITH =, tstzrange(start_time, end_time, '[)'::text) WITH &&) WHERE ((status <> 'cancelled'::text));


--
-- Name: appointments appointments_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.appointments
    ADD CONSTRAINT appointments_pkey PRIMARY KEY (id);


--
-- Name: customers customers_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_pkey PRIMARY KEY (id);


--
-- Name: customers customers_profile_id_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_profile_id_id_key UNIQUE (profile_id, id);


--
-- Name: customers customers_profile_id_normalized_phone_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_profile_id_normalized_phone_key UNIQUE (profile_id, normalized_phone);


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);


--
-- Name: profiles profiles_slug_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_slug_key UNIQUE (slug);


--
-- Name: services services_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_pkey PRIMARY KEY (id);


--
-- Name: services services_profile_id_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_profile_id_id_key UNIQUE (profile_id, id);


--
-- Name: booking_rate_limits_window_idx; Type: INDEX; Schema: phase2_private; Owner: postgres
--

CREATE INDEX booking_rate_limits_window_idx ON phase2_private.booking_rate_limits USING btree (window_started_at);


--
-- Name: appointments_profile_customer_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX appointments_profile_customer_idx ON public.appointments USING btree (profile_id, customer_id);


--
-- Name: appointments_profile_service_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX appointments_profile_service_idx ON public.appointments USING btree (profile_id, service_id);


--
-- Name: appointments_profile_start_idx; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX appointments_profile_start_idx ON public.appointments USING btree (profile_id, start_time);


--
-- Name: appointments phase2b_pilot_write_gate_appointments; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER phase2b_pilot_write_gate_appointments BEFORE INSERT OR DELETE OR UPDATE ON public.appointments FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();


--
-- Name: customers phase2b_pilot_write_gate_customers; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER phase2b_pilot_write_gate_customers BEFORE INSERT OR DELETE OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();


--
-- Name: profiles phase2b_pilot_write_gate_profiles; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER phase2b_pilot_write_gate_profiles BEFORE INSERT OR DELETE OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();


--
-- Name: services phase2b_pilot_write_gate_services; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER phase2b_pilot_write_gate_services BEFORE INSERT OR DELETE OR UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();


--
-- Name: appointment_cancellation_tokens appointment_cancellation_tokens_appointment_id_fkey; Type: FK CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.appointment_cancellation_tokens
    ADD CONSTRAINT appointment_cancellation_tokens_appointment_id_fkey FOREIGN KEY (appointment_id) REFERENCES public.appointments(id) ON DELETE CASCADE;


--
-- Name: customer_hub_access_tokens customer_hub_access_customer_fkey; Type: FK CONSTRAINT; Schema: phase2_private; Owner: postgres
--

ALTER TABLE ONLY phase2_private.customer_hub_access_tokens
    ADD CONSTRAINT customer_hub_access_customer_fkey FOREIGN KEY (profile_id, customer_id) REFERENCES public.customers(profile_id, id) ON UPDATE RESTRICT ON DELETE CASCADE;


--
-- Name: appointments appointments_profile_customer_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.appointments
    ADD CONSTRAINT appointments_profile_customer_fkey FOREIGN KEY (profile_id, customer_id) REFERENCES public.customers(profile_id, id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: appointments appointments_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.appointments
    ADD CONSTRAINT appointments_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: appointments appointments_profile_service_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.appointments
    ADD CONSTRAINT appointments_profile_service_fkey FOREIGN KEY (profile_id, service_id) REFERENCES public.services(profile_id, id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: customers customers_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: profiles profiles_auth_user_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_auth_user_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: services services_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.services
    ADD CONSTRAINT services_profile_id_fkey FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON UPDATE RESTRICT ON DELETE RESTRICT;


--
-- Name: appointments; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.appointments ENABLE ROW LEVEL SECURITY;

--
-- Name: customers; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;

--
-- Name: appointments phase2a_appointments_owner_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_appointments_owner_select ON public.appointments FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = profile_id));


--
-- Name: profiles phase2a_profiles_owner_insert; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_profiles_owner_insert ON public.profiles FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = id));


--
-- Name: profiles phase2a_profiles_owner_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_profiles_owner_select ON public.profiles FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = id));


--
-- Name: profiles phase2a_profiles_owner_update; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_profiles_owner_update ON public.profiles FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = id)) WITH CHECK ((( SELECT auth.uid() AS uid) = id));


--
-- Name: services phase2a_services_owner_insert; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_services_owner_insert ON public.services FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = profile_id));


--
-- Name: services phase2a_services_owner_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_services_owner_select ON public.services FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = profile_id));


--
-- Name: services phase2a_services_owner_update; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2a_services_owner_update ON public.services FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = profile_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = profile_id));


--
-- Name: appointments phase2b_appointments_executor_insert; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_appointments_executor_insert ON public.appointments FOR INSERT TO booking_executor WITH CHECK (true);


--
-- Name: appointments phase2b_appointments_executor_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_appointments_executor_select ON public.appointments FOR SELECT TO booking_executor USING (true);


--
-- Name: appointments phase2b_appointments_executor_update; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_appointments_executor_update ON public.appointments FOR UPDATE TO booking_executor USING (true) WITH CHECK (true);


--
-- Name: customers phase2b_customers_executor_insert; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_customers_executor_insert ON public.customers FOR INSERT TO booking_executor WITH CHECK (true);


--
-- Name: customers phase2b_customers_executor_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_customers_executor_select ON public.customers FOR SELECT TO booking_executor USING (true);


--
-- Name: customers phase2b_customers_owner_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_customers_owner_select ON public.customers FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = profile_id));


--
-- Name: profiles phase2b_profiles_executor_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_profiles_executor_select ON public.profiles FOR SELECT TO booking_executor USING (true);


--
-- Name: services phase2b_services_executor_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY phase2b_services_executor_select ON public.services FOR SELECT TO booking_executor USING (true);


--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: services; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA phase2_private; Type: ACL; Schema: -; Owner: postgres
--

GRANT USAGE ON SCHEMA phase2_private TO booking_executor;


--
-- Name: FUNCTION create_appointment(p_profile_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_customer_id uuid, p_cancellation_token_hash text); Type: ACL; Schema: phase2_private; Owner: booking_executor
--

REVOKE ALL ON FUNCTION phase2_private.create_appointment(p_profile_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_customer_id uuid, p_cancellation_token_hash text) FROM PUBLIC;


--
-- Name: FUNCTION guard_pilot_writes(); Type: ACL; Schema: phase2_private; Owner: booking_executor
--

REVOKE ALL ON FUNCTION phase2_private.guard_pilot_writes() FROM PUBLIC;
GRANT ALL ON FUNCTION phase2_private.guard_pilot_writes() TO postgres;


--
-- Name: FUNCTION lock_customer(p_profile_id uuid, p_normalized_phone text, p_customer_id uuid); Type: ACL; Schema: phase2_private; Owner: postgres
--

REVOKE ALL ON FUNCTION phase2_private.lock_customer(p_profile_id uuid, p_normalized_phone text, p_customer_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION phase2_private.lock_customer(p_profile_id uuid, p_normalized_phone text, p_customer_id uuid) TO booking_executor;


--
-- Name: FUNCTION lock_profile_by_id(p_profile_id uuid); Type: ACL; Schema: phase2_private; Owner: postgres
--

REVOKE ALL ON FUNCTION phase2_private.lock_profile_by_id(p_profile_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION phase2_private.lock_profile_by_id(p_profile_id uuid) TO booking_executor;


--
-- Name: FUNCTION lock_profile_by_slug(p_slug text); Type: ACL; Schema: phase2_private; Owner: postgres
--

REVOKE ALL ON FUNCTION phase2_private.lock_profile_by_slug(p_slug text) FROM PUBLIC;
GRANT ALL ON FUNCTION phase2_private.lock_profile_by_slug(p_slug text) TO booking_executor;


--
-- Name: FUNCTION lock_service_rows(p_profile_id uuid, p_service_ids uuid[]); Type: ACL; Schema: phase2_private; Owner: postgres
--

REVOKE ALL ON FUNCTION phase2_private.lock_service_rows(p_profile_id uuid, p_service_ids uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION phase2_private.lock_service_rows(p_profile_id uuid, p_service_ids uuid[]) TO booking_executor;


--
-- Name: FUNCTION pilot_writes_enabled(); Type: ACL; Schema: phase2_private; Owner: booking_executor
--

REVOKE ALL ON FUNCTION phase2_private.pilot_writes_enabled() FROM PUBLIC;


--
-- Name: FUNCTION resolve_jerusalem_label(p_local_label timestamp without time zone); Type: ACL; Schema: phase2_private; Owner: booking_executor
--

REVOKE ALL ON FUNCTION phase2_private.resolve_jerusalem_label(p_local_label timestamp without time zone) FROM PUBLIC;


--
-- Name: FUNCTION resolve_opening_window(p_profile_id uuid, p_local_date date); Type: ACL; Schema: phase2_private; Owner: booking_executor
--

REVOKE ALL ON FUNCTION phase2_private.resolve_opening_window(p_profile_id uuid, p_local_date date) FROM PUBLIC;


--
-- Name: FUNCTION validate_slot(p_profile_id uuid, p_service_id uuid, p_start_at timestamp with time zone, p_ignore_appointment_id uuid); Type: ACL; Schema: phase2_private; Owner: booking_executor
--

REVOKE ALL ON FUNCTION phase2_private.validate_slot(p_profile_id uuid, p_service_id uuid, p_start_at timestamp with time zone, p_ignore_appointment_id uuid) FROM PUBLIC;


--
-- Name: FUNCTION booking_create(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.booking_create(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.booking_create(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) TO booking_api;


--
-- Name: FUNCTION booking_create_with_customer_hub(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text, p_customer_hub_token_hash text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.booking_create_with_customer_hub(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text, p_customer_hub_token_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.booking_create_with_customer_hub(p_slug text, p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text, p_customer_hub_token_hash text) TO booking_api;


--
-- Name: FUNCTION consume_booking_rate_limit(p_bucket_hash text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.consume_booking_rate_limit(p_bucket_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.consume_booking_rate_limit(p_bucket_hash text) TO booking_api;


--
-- Name: FUNCTION customer_appointment_management(p_token_hash text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.customer_appointment_management(p_token_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.customer_appointment_management(p_token_hash text) TO booking_api;


--
-- Name: FUNCTION customer_cancel_appointment(p_token_hash text, p_reason text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.customer_cancel_appointment(p_token_hash text, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.customer_cancel_appointment(p_token_hash text, p_reason text) TO booking_api;


--
-- Name: FUNCTION customer_hub_appointments(p_token_hash text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.customer_hub_appointments(p_token_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.customer_hub_appointments(p_token_hash text) TO booking_api;


--
-- Name: FUNCTION customer_hub_cancel_appointment(p_token_hash text, p_appointment_id uuid, p_reason text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.customer_hub_cancel_appointment(p_token_hash text, p_appointment_id uuid, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.customer_hub_cancel_appointment(p_token_hash text, p_appointment_id uuid, p_reason text) TO booking_api;


--
-- Name: FUNCTION owner_create_appointment(p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.owner_create_appointment(p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.owner_create_appointment(p_service_id uuid, p_local_date date, p_local_start time without time zone, p_customer_name text, p_normalized_phone text, p_cancellation_token_hash text) TO authenticated;


--
-- Name: FUNCTION owner_reschedule_appointment(p_appointment_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.owner_reschedule_appointment(p_appointment_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION public.owner_reschedule_appointment(p_appointment_id uuid, p_service_id uuid, p_local_date date, p_local_start time without time zone) TO authenticated;


--
-- Name: FUNCTION owner_transition_appointment(p_appointment_id uuid, p_to_status text); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.owner_transition_appointment(p_appointment_id uuid, p_to_status text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.owner_transition_appointment(p_appointment_id uuid, p_to_status text) TO authenticated;


--
-- Name: FUNCTION phase2a_weekly_hours_valid(hours jsonb); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.phase2a_weekly_hours_valid(hours jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.phase2a_weekly_hours_valid(hours jsonb) TO service_role;
GRANT ALL ON FUNCTION public.phase2a_weekly_hours_valid(hours jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.phase2a_weekly_hours_valid(hours jsonb) TO booking_executor;


--
-- Name: FUNCTION public_available_slots(p_slug text, p_service_id uuid, p_local_date date); Type: ACL; Schema: public; Owner: booking_executor
--

REVOKE ALL ON FUNCTION public.public_available_slots(p_slug text, p_service_id uuid, p_local_date date) FROM PUBLIC;
GRANT ALL ON FUNCTION public.public_available_slots(p_slug text, p_service_id uuid, p_local_date date) TO anon;
GRANT ALL ON FUNCTION public.public_available_slots(p_slug text, p_service_id uuid, p_local_date date) TO authenticated;


--
-- Name: FUNCTION public_booking_catalog(p_slug text); Type: ACL; Schema: public; Owner: booking_executor
--

GRANT ALL ON FUNCTION public.public_booking_catalog(p_slug text) TO anon;
GRANT ALL ON FUNCTION public.public_booking_catalog(p_slug text) TO authenticated;
GRANT ALL ON FUNCTION public.public_booking_catalog(p_slug text) TO service_role;


--
-- Name: TABLE appointment_cancellation_tokens; Type: ACL; Schema: phase2_private; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE phase2_private.appointment_cancellation_tokens TO booking_executor;


--
-- Name: TABLE booking_rate_limits; Type: ACL; Schema: phase2_private; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE phase2_private.booking_rate_limits TO booking_executor;


--
-- Name: TABLE customer_hub_access_tokens; Type: ACL; Schema: phase2_private; Owner: postgres
--

GRANT SELECT,INSERT ON TABLE phase2_private.customer_hub_access_tokens TO booking_executor;


--
-- Name: TABLE pilot_control; Type: ACL; Schema: phase2_private; Owner: postgres
--

GRANT SELECT ON TABLE phase2_private.pilot_control TO booking_executor;


--
-- Name: TABLE appointments; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT ON TABLE public.appointments TO authenticated;
GRANT SELECT ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(id) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.profile_id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(profile_id) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.service_id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(service_id),UPDATE(service_id) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.customer_name; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(customer_name) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.customer_phone; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(customer_phone) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.start_time; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(start_time),UPDATE(start_time) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.end_time; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(end_time),UPDATE(end_time) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.status; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(status),UPDATE(status) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.duration_minutes_snapshot; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(duration_minutes_snapshot),UPDATE(duration_minutes_snapshot) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.customer_id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(customer_id) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.price_snapshot; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(price_snapshot),UPDATE(price_snapshot) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.cancelled_at; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(cancelled_at) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.cancelled_by; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(cancelled_by) ON TABLE public.appointments TO booking_executor;


--
-- Name: COLUMN appointments.cancellation_reason; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(cancellation_reason) ON TABLE public.appointments TO booking_executor;


--
-- Name: TABLE customers; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT ON TABLE public.customers TO authenticated;
GRANT SELECT,INSERT ON TABLE public.customers TO booking_executor;


--
-- Name: TABLE profiles; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.profiles TO service_role;
GRANT SELECT ON TABLE public.profiles TO authenticated;
GRANT SELECT ON TABLE public.profiles TO booking_executor;


--
-- Name: COLUMN profiles.id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(id) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.business_name; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(business_name),UPDATE(business_name) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.slug; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(slug),UPDATE(slug) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.address; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(address),UPDATE(address) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.instagram; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(instagram),UPDATE(instagram) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.weekly_hours; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(weekly_hours),UPDATE(weekly_hours) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.gallery_urls; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(gallery_urls),UPDATE(gallery_urls) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.slot_interval_minutes; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(slot_interval_minutes),UPDATE(slot_interval_minutes) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.cancellation_notice_hours; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(cancellation_notice_hours) ON TABLE public.profiles TO authenticated;


--
-- Name: COLUMN profiles.city; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT(city),UPDATE(city) ON TABLE public.profiles TO authenticated;
GRANT SELECT(city) ON TABLE public.profiles TO booking_executor;


--
-- Name: COLUMN profiles.customer_information; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT(customer_information),UPDATE(customer_information) ON TABLE public.profiles TO authenticated;
GRANT SELECT(customer_information) ON TABLE public.profiles TO booking_executor;


--
-- Name: TABLE services; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.services TO service_role;
GRANT SELECT ON TABLE public.services TO authenticated;
GRANT SELECT ON TABLE public.services TO booking_executor;


--
-- Name: COLUMN services.profile_id; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(profile_id) ON TABLE public.services TO authenticated;


--
-- Name: COLUMN services.name; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(name),UPDATE(name) ON TABLE public.services TO authenticated;


--
-- Name: COLUMN services.duration_minutes; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(duration_minutes),UPDATE(duration_minutes) ON TABLE public.services TO authenticated;


--
-- Name: COLUMN services.price; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(price),UPDATE(price) ON TABLE public.services TO authenticated;


--
-- Name: COLUMN services.is_active; Type: ACL; Schema: public; Owner: postgres
--

GRANT INSERT(is_active),UPDATE(is_active) ON TABLE public.services TO authenticated;


--
-- PostgreSQL database dump complete
--

\unrestrict 01bbv1O1CldyuQgt52HF17J0eHmre6TVw3uoj0R1W8PRN3MoSDORbjHfKBmv4XH

