-- Add multiple working intervals per weekday while preserving legacy start/end schedules.
-- Prepared locally only. Do not execute against hosted databases without separate approval.

BEGIN;

-- Transaction-scoped owner compatibility: restore exact prior memberships before COMMIT.
GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;

CREATE OR REPLACE FUNCTION public.phase2a_weekly_hours_valid(hours jsonb)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = pg_catalog
AS $_$
DECLARE
  day_key text;
  day_value jsonb;
  interval_value jsonb;
  intervals jsonb;
  opens text;
  closes text;
  previous_end text;
  previous_start text;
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
      IF day_value ? 'intervals' THEN
        intervals := day_value->'intervals';
        IF jsonb_typeof(intervals) <> 'array' OR jsonb_array_length(intervals) = 0 THEN RETURN false; END IF;
        previous_start := NULL;
        previous_end := NULL;
        FOR interval_value IN SELECT value FROM jsonb_array_elements(intervals) LOOP
          IF jsonb_typeof(interval_value) <> 'object' THEN RETURN false; END IF;
          opens := interval_value->>'start';
          closes := interval_value->>'end';
          IF opens IS NULL OR closes IS NULL
             OR opens !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
             OR closes !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
             OR opens >= closes THEN RETURN false; END IF;
          IF previous_end IS NOT NULL
             AND (opens < previous_end OR opens < previous_start) THEN RETURN false; END IF;
          previous_start := opens;
          previous_end := closes;
        END LOOP;
      ELSE
        IF opens IS NULL OR closes IS NULL OR opens >= closes THEN RETURN false; END IF;
      END IF;
    END IF;
  END LOOP;
  RETURN true;
END;
$_$;

SET ROLE booking_executor;

CREATE OR REPLACE FUNCTION phase2_private.resolve_opening_window(p_profile_id uuid, p_local_date date)
RETURNS TABLE(result_code text, opening_local timestamp without time zone,
              closing_local timestamp without time zone,
              opening_instant timestamp with time zone,
              closing_instant timestamp with time zone,
              slot_interval integer)
LANGUAGE plpgsql STABLE
SET search_path = pg_catalog
AS $_$
DECLARE
  v_weekly_hours jsonb;
  v_slot_interval integer;
  v_day jsonb;
  v_intervals jsonb;
  interval_value jsonb;
  v_open_text text;
  v_close_text text;
  v_open_local timestamp without time zone;
  v_close_local timestamp without time zone;
  v_open_count bigint;
  v_close_count bigint;
  v_open_instant timestamptz;
  v_close_instant timestamptz;
BEGIN
  IF p_local_date IS NULL OR NOT isfinite(p_local_date) THEN
    RETURN QUERY SELECT 'INVALID_LOCAL_DATE'::text, NULL::timestamp, NULL::timestamp,
      NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  SELECT p.weekly_hours, p.slot_interval_minutes
  INTO v_weekly_hours, v_slot_interval
  FROM public.profiles AS p
  WHERE p.id = p_profile_id;
  IF NOT FOUND THEN
    RETURN QUERY SELECT 'BUSINESS_NOT_FOUND'::text, NULL::timestamp, NULL::timestamp,
      NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  IF v_weekly_hours IS NULL OR v_weekly_hours = 'null'::jsonb
     OR jsonb_typeof(v_weekly_hours) <> 'object'
     OR NOT public.phase2a_weekly_hours_valid(v_weekly_hours)
     OR v_slot_interval NOT IN (10,15,20,30) THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text, NULL::timestamp, NULL::timestamp,
      NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  v_day := v_weekly_hours -> extract(dow FROM p_local_date)::integer::text;
  IF v_day IS NULL OR v_day = 'null'::jsonb
     OR jsonb_typeof(v_day) IS DISTINCT FROM 'object'
     OR v_day->'is_open' IS DISTINCT FROM 'true'::jsonb THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text, NULL::timestamp, NULL::timestamp,
      NULL::timestamptz, NULL::timestamptz, NULL::integer;
    RETURN;
  END IF;

  IF v_day ? 'intervals' THEN
    v_intervals := v_day->'intervals';
  ELSE
    v_intervals := jsonb_build_array(jsonb_build_object('start', v_day->>'start', 'end', v_day->>'end'));
  END IF;

  FOR interval_value IN SELECT value FROM jsonb_array_elements(v_intervals) LOOP
    v_open_text := interval_value->>'start';
    v_close_text := interval_value->>'end';
    IF v_open_text IS NULL OR v_close_text IS NULL
       OR v_open_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
       OR v_close_text !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
       OR v_open_text >= v_close_text THEN CONTINUE; END IF;

    v_open_local := p_local_date + v_open_text::time;
    v_close_local := p_local_date + v_close_text::time;
    SELECT count(*), min(r.candidate_instant)
    INTO v_open_count, v_open_instant
    FROM phase2_private.resolve_jerusalem_label(v_open_local) AS r;
    SELECT count(*), min(r.candidate_instant)
    INTO v_close_count, v_close_instant
    FROM phase2_private.resolve_jerusalem_label(v_close_local) AS r;

    IF v_open_count = 1 AND v_close_count = 1
       AND v_open_instant IS NOT NULL AND v_close_instant IS NOT NULL
       AND v_close_instant > v_open_instant THEN
      RETURN QUERY SELECT 'OK'::text, v_open_local, v_close_local,
        v_open_instant, v_close_instant, v_slot_interval;
    END IF;
  END LOOP;
END;
$_$;

CREATE OR REPLACE FUNCTION phase2_private.validate_slot(
  p_profile_id uuid,
  p_service_id uuid,
  p_start_at timestamptz,
  p_ignore_appointment_id uuid
)
RETURNS TABLE(result_code text, validated_end_at timestamptz,
              validated_duration integer, validated_price numeric)
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
DECLARE
  v_duration integer;
  v_price numeric;
  v_active boolean;
  v_local_start timestamp without time zone;
  v_window record;
  v_in_window boolean := false;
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
     OR v_price = 'NaN'::numeric OR v_price = 'Infinity'::numeric OR v_price = '-Infinity'::numeric THEN
    RETURN QUERY SELECT 'SERVICE_NOT_FOUND'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  v_local_start := p_start_at AT TIME ZONE 'Asia/Jerusalem';
  IF v_local_start <> date_trunc('minute', v_local_start) THEN
    RETURN QUERY SELECT 'INVALID_START'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  v_end_at := p_start_at + make_interval(mins => v_duration);
  FOR v_window IN SELECT * FROM phase2_private.resolve_opening_window(p_profile_id, v_local_start::date) LOOP
    IF v_window.result_code = 'OK'
       AND v_local_start >= v_window.opening_local
       AND v_local_start < v_window.closing_local
       AND v_end_at <= v_window.closing_instant THEN
      v_in_window := true;
      SELECT count(*), min(r.candidate_instant)
      INTO v_start_count, v_resolved_start
      FROM phase2_private.resolve_jerusalem_label(v_local_start) AS r;
      IF v_start_count <> 1 OR v_resolved_start IS DISTINCT FROM p_start_at THEN
        RETURN QUERY SELECT 'INVALID_START'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
        RETURN;
      END IF;
      v_delta_seconds := extract(epoch FROM (v_local_start - v_window.opening_local))::bigint;
      IF v_delta_seconds < 0 OR mod(v_delta_seconds, v_window.slot_interval::bigint * 60) <> 0 THEN
        RETURN QUERY SELECT 'OFF_GRID'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
        RETURN;
      END IF;
      EXIT;
    END IF;
  END LOOP;

  IF NOT v_in_window THEN
    RETURN QUERY SELECT 'OUTSIDE_HOURS'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;
  IF p_start_at <= clock_timestamp() THEN
    RETURN QUERY SELECT 'PAST_APPOINTMENT'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.appointments AS a
    WHERE a.profile_id = p_profile_id
      AND a.status <> 'cancelled'
      AND (p_ignore_appointment_id IS NULL OR a.id <> p_ignore_appointment_id)
      AND tstzrange(a.start_time, a.end_time, '[)')
          && tstzrange(p_start_at, v_end_at, '[)')
  ) INTO v_conflict;
  IF v_conflict THEN
    RETURN QUERY SELECT 'SLOT_CONFLICT'::text, NULL::timestamptz, NULL::integer, NULL::numeric;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'OK'::text, v_end_at, v_duration, v_price;
END;
$$;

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
  IF p_local_date < (clock_timestamp() AT TIME ZONE 'Asia/Jerusalem')::date THEN RETURN; END IF;

  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.slug = p_slug AND p.business_status = 'active';
  IF NOT FOUND THEN RETURN; END IF;

  SELECT s.duration_minutes, s.is_active INTO v_duration, v_active
  FROM public.services AS s
  WHERE s.id = p_service_id AND s.profile_id = v_profile_id;
  IF NOT FOUND OR NOT v_active OR v_duration IS NULL OR v_duration <= 0 THEN RETURN; END IF;

  FOR v_window IN SELECT * FROM phase2_private.resolve_opening_window(v_profile_id, p_local_date) LOOP
    IF v_window.result_code <> 'OK' THEN CONTINUE; END IF;
    v_local_candidate := v_window.opening_local;
    WHILE v_local_candidate < v_window.closing_local LOOP
      SELECT count(*), min(r.candidate_instant)
      INTO v_resolution_count, v_candidate_instant
      FROM phase2_private.resolve_jerusalem_label(v_local_candidate) AS r;
      IF v_resolution_count = 1 THEN
        SELECT * INTO v_check
        FROM phase2_private.validate_slot(v_profile_id, p_service_id, v_candidate_instant, NULL);
        IF v_check.result_code = 'OK' THEN
          RETURN QUERY SELECT v_candidate_instant, to_char(v_local_candidate, 'HH24:MI');
        END IF;
      END IF;
      v_local_candidate := v_local_candidate
        + make_interval(mins => v_window.slot_interval);
    END LOOP;
  END LOOP;
  RETURN;
EXCEPTION WHEN OTHERS THEN
  RETURN;
END;
$function$;

REVOKE ALL ON FUNCTION phase2_private.resolve_opening_window(uuid,date)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.validate_slot(uuid,uuid,timestamptz,uuid)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.public_available_slots(text,uuid,date)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.public_available_slots(text,uuid,date)
  TO anon, authenticated;

RESET ROLE;

REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;

ALTER FUNCTION public.phase2a_weekly_hours_valid(jsonb) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.phase2a_weekly_hours_valid(jsonb)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.phase2a_weekly_hours_valid(jsonb)
  TO authenticated, service_role, booking_executor;

-- Remove temporary SET membership and restore the pre-migration postgres membership.
REVOKE booking_executor FROM postgres GRANTED BY postgres;
GRANT booking_executor TO postgres WITH INHERIT FALSE, SET FALSE GRANTED BY postgres;

COMMIT;
