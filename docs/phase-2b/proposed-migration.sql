-- PHASE 2B DESIGN/TEST PROPOSAL ONLY. DO NOT RUN AGAINST PRODUCTION.
-- Production already has separately verified Phase 2A/2B roles, RPCs, and
-- booking constraints. This file is not the source of that deployed state.
-- Its one-shot preflight intentionally aborts when those Phase 2B objects exist.
-- Use only for review and the isolated synthetic harness; never replay it.
-- This file is deliberately outside automatic Supabase migration discovery.
--
-- Trust boundary:
--   anon/authenticated: safe catalog/availability; owner RPCs for authenticated.
--   booking_api: dedicated server-only LOGIN role for a Next.js Route Handler
--     using a restricted PostgreSQL connection. This role has EXECUTE only on
--     booking_create, consume_booking_rate_limit,
--     customer_appointment_management, and customer_cancel_appointment; it has
--     no table access. No password is embedded here; an
--     isolated/production operator must provision its credential out-of-band.
--     The server normalizes raw input with pinned libphonenumber metadata before
--     invocation. Do not issue credentials to browsers. Do not sign custom JWTs
--     with the project-wide Supabase JWT secret for this purpose.
--   booking_executor: NOLOGIN, NOBYPASSRLS owner of narrowly granted SECURITY
--     DEFINER application functions. It is not a member of booking_api/
--     authenticator and is never granted to app roles. Private row-lock helpers
--     remain postgres-owned because PostgreSQL requires UPDATE privilege for
--     SELECT row-lock clauses.
--
-- Supabase deployment assumptions requiring isolated/local-Supabase verification:
--   * The managed PostgreSQL/pooler permits a custom LOGIN role with a separately
--     provisioned credential and TLS connection from the trusted Next.js server.
--   * The server-only connection never enters browser bundles/logs and uses only
--     the booking_api role. Do not reuse service_role credentials.
--   * auth.uid() reads the authenticated owner JWT inside owner SECURITY DEFINER routines.
--   * `phase2_private` is not included in PostgREST's exposed schemas.
--
-- Public creation and owner rescheduling accept Jerusalem-local DATE + TIME,
-- not only timestamptz. This preserves the requested wall-clock label so a
-- nonexistent/ambiguous label cannot be normalized by a browser before the DB
-- sees it. The DB resolves that label to exactly one instant.
--
-- Lock order for every mutation: profile -> service rows in UUID order ->
-- customer (creation only) -> appointment. The exclusion constraint remains the
-- final authority. This transaction installs every protected routine/grant before
-- dropping the Phase 2A barrier; a failure rolls the whole cutover back.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '120s';
SET LOCAL search_path = pg_catalog;

LOCK TABLE public.profiles, public.services, public.appointments IN ACCESS EXCLUSIVE MODE;

DO $phase2b_preflight$
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Phase 2B blocked: migration must run as the reviewed postgres owner role';
  END IF;
  IF session_user = 'cli_login_postgres' AND (
    NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_roles
      WHERE rolname='cli_login_postgres' AND rolcanlogin AND NOT rolsuper
        AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
        AND NOT rolbypassrls AND NOT rolinherit
        AND rolvaliduntil > pg_catalog.clock_timestamp()
    )
    OR (SELECT count(*) FROM pg_catalog.pg_auth_members m
        JOIN pg_catalog.pg_roles member_role ON member_role.oid=m.member
        JOIN pg_catalog.pg_roles granted_role ON granted_role.oid=m.roleid
        WHERE member_role.rolname='cli_login_postgres'
          AND granted_role.rolname='postgres'
          AND m.set_option AND NOT m.inherit_option AND NOT m.admin_option) <> 1
    OR (SELECT count(*) FROM pg_catalog.pg_auth_members m
        JOIN pg_catalog.pg_roles member_role ON member_role.oid=m.member
        WHERE member_role.rolname='cli_login_postgres') <> 1
    OR EXISTS (SELECT 1 FROM pg_catalog.pg_stat_activity
               WHERE usename='cli_login_postgres' AND pid <> pg_catalog.pg_backend_pid())
  ) THEN
    RAISE EXCEPTION 'Phase 2B blocked: cli_login_postgres is not the sole verified temporary migration session';
  END IF;
  IF to_regclass('public.profiles') IS NULL
     OR to_regclass('public.services') IS NULL
     OR to_regclass('public.appointments') IS NULL THEN
    RAISE EXCEPTION 'Phase 2B blocked: expected Phase 2A base tables are missing';
  END IF;
  IF to_regclass('auth.users') IS NULL OR to_regprocedure('auth.uid()') IS NULL THEN
    RAISE EXCEPTION 'Phase 2B blocked: Supabase Auth schema is unavailable';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname='service_role') THEN
    RAISE EXCEPTION 'Phase 2B blocked: Supabase service_role is unavailable for explicit appointment privilege revocation';
  END IF;
  IF pg_catalog.pg_has_role('service_role','anon','MEMBER')
     OR pg_catalog.pg_has_role('service_role','authenticated','MEMBER') THEN
    RAISE EXCEPTION 'Phase 2B blocked: service_role inherits anon/authenticated memberships; reconcile role graph before changing table access';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class AS c
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(c.relacl, pg_catalog.acldefault('r', c.relowner))
    ) AS acl
    JOIN pg_catalog.pg_roles AS grantee ON grantee.oid=acl.grantee
    WHERE c.oid = 'public.appointments'::regclass
      AND grantee.rolname='authenticator'
      AND acl.privilege_type IN
        ('SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN')
  ) OR EXISTS (
    SELECT 1
    FROM pg_catalog.pg_attribute AS a
    CROSS JOIN LATERAL pg_catalog.aclexplode(a.attacl) AS acl
    JOIN pg_catalog.pg_roles AS grantee ON grantee.oid=acl.grantee
    WHERE a.attrelid = 'public.appointments'::regclass
      AND a.attnum > 0 AND NOT a.attisdropped
      AND a.attacl IS NOT NULL
      AND grantee.rolname='authenticator'
      AND acl.privilege_type IN ('SELECT','INSERT','UPDATE','REFERENCES')
  ) THEN
    RAISE EXCEPTION 'Phase 2B blocked: authenticator has direct appointment/customer ACLs; only its anon/authenticated role-assumption path is reviewed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles
             WHERE rolname IN ('booking_executor','booking_api')) THEN
    RAISE EXCEPTION 'Phase 2B blocked: booking roles already exist; inspect role drift';
  END IF;
  IF to_regnamespace('phase2_private') IS NOT NULL
     OR to_regclass('public.customers') IS NOT NULL
      OR to_regclass('phase2_private.pilot_control') IS NOT NULL
      OR to_regclass('phase2_private.booking_rate_limits') IS NOT NULL
    OR to_regprocedure('public.booking_create(text,uuid,date,time without time zone,text,text,text)') IS NOT NULL
     OR to_regprocedure('public.public_available_slots(text,uuid,date)') IS NOT NULL THEN
    RAISE EXCEPTION 'Phase 2B blocked: Phase 2B objects already exist; reconcile drift';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_trigger t
       WHERE t.tgrelid='public.appointments'::regclass
         AND t.tgname='phase2a_appointment_write_barrier'
         AND NOT t.tgisinternal
     ) OR to_regprocedure('public.phase2a_block_appointment_writes()') IS NULL THEN
    RAISE EXCEPTION 'Phase 2B blocked: expected active Phase 2A appointment barrier is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='appointments_no_overlap' AND contype='x') THEN
    RAISE EXCEPTION 'Phase 2B blocked: Phase 2A overlap exclusion constraint is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='appointments_duration_integrity_check')
     OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
                    WHERE conrelid='public.profiles'::regclass
                      AND conname='profiles_slot_interval_minutes_check')
     OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
                    WHERE conrelid='public.services'::regclass
                      AND conname='services_duration_minutes_positive') THEN
    RAISE EXCEPTION 'Phase 2B blocked: Phase 2A duration/grid foundation is incomplete';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.services AS s
    WHERE s.price IS NULL OR s.price < 0
       OR s.price = 'NaN'::numeric
       OR s.price = 'Infinity'::numeric
       OR s.price = '-Infinity'::numeric
  ) THEN
    RAISE EXCEPTION 'Phase 2B blocked: a service has a negative or non-finite price; explicitly remediate before cutover';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_catalog.pg_class
          WHERE oid='public.profiles'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_catalog.pg_class
             WHERE oid='public.services'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_catalog.pg_class
             WHERE oid='public.appointments'::regclass) THEN
    RAISE EXCEPTION 'Phase 2B blocked: Phase 2A RLS is not enabled';
  END IF;
  IF has_table_privilege('anon','public.appointments','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('anon','public.appointments','SELECT,INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('authenticated','public.appointments','INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('authenticated','public.appointments','INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B blocked: Phase 2A appointment privileges are broader than expected';
  END IF;
  IF NOT has_table_privilege('authenticated','public.appointments','SELECT') THEN
    RAISE EXCEPTION 'Phase 2B blocked: owner appointment SELECT grant is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_class c
             JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
             WHERE n.nspname='public' AND c.relname IN ('profiles','services','appointments')
               AND pg_catalog.pg_get_userbyid(c.relowner)='service_role') THEN
    RAISE EXCEPTION 'Phase 2B blocked: service_role owns a protected base table';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema='public'
               AND ((table_name='appointments'
                     AND column_name IN ('customer_id','price_snapshot','cancelled_at','cancelled_by','cancellation_reason'))
                 OR (table_name='profiles' AND column_name='cancellation_notice_hours'))) THEN
    RAISE EXCEPTION 'Phase 2B blocked: expected schema already contains Phase 2B columns';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_policies
             WHERE schemaname='public' AND policyname LIKE 'phase2b_%') THEN
    RAISE EXCEPTION 'Phase 2B blocked: Phase 2B policy names already exist';
  END IF;
END;
$phase2b_preflight$;

-- These roles are deliberately distinct. booking_api is a dedicated server-only
-- database login with no table privileges; its password must be set outside this
-- migration. booking_executor owns controlled SECURITY DEFINER functions and
-- does not have LOGIN or BYPASSRLS; policies below scope its function table access.
CREATE ROLE booking_executor
  NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
-- Supabase's managed postgres role is not a superuser; grant SET ROLE only while
-- transferring SECURITY DEFINER ownership, then revoke it before final audits.
GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE;
CREATE ROLE booking_api
  LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;

ALTER TABLE public.profiles
  ADD COLUMN cancellation_notice_hours integer NOT NULL DEFAULT 24,
  ADD CONSTRAINT profiles_cancellation_notice_hours_check
    CHECK (cancellation_notice_hours BETWEEN 0 AND 720);
GRANT UPDATE (cancellation_notice_hours) ON public.profiles TO authenticated;

CREATE SCHEMA phase2_private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA phase2_private FROM PUBLIC, anon, authenticated, booking_api;
GRANT USAGE ON SCHEMA phase2_private TO booking_executor;

CREATE TABLE phase2_private.pilot_control (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  writes_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);
INSERT INTO phase2_private.pilot_control (singleton, writes_enabled) VALUES (true, false);
REVOKE ALL ON TABLE phase2_private.pilot_control
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT SELECT ON TABLE phase2_private.pilot_control TO booking_executor;

CREATE FUNCTION phase2_private.pilot_writes_enabled()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT COALESCE((SELECT control.writes_enabled
                   FROM phase2_private.pilot_control AS control
                   WHERE control.singleton), false)
$function$;

CREATE TABLE phase2_private.booking_rate_limits (
  bucket_hash text PRIMARY KEY CHECK (bucket_hash ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz NOT NULL,
  attempt_count integer NOT NULL CHECK (attempt_count > 0)
);
CREATE INDEX booking_rate_limits_window_idx
  ON phase2_private.booking_rate_limits (window_started_at);
REVOKE ALL ON TABLE phase2_private.booking_rate_limits
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE phase2_private.booking_rate_limits
  TO booking_executor;

CREATE TABLE phase2_private.appointment_cancellation_tokens (
  appointment_id uuid PRIMARY KEY REFERENCES public.appointments(id) ON DELETE CASCADE,
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  expires_at timestamptz NOT NULL
);
REVOKE ALL ON TABLE phase2_private.appointment_cancellation_tokens
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;

CREATE FUNCTION public.consume_booking_rate_limit(p_bucket_hash text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE FUNCTION phase2_private.guard_pilot_writes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT phase2_private.pilot_writes_enabled() THEN
    RAISE EXCEPTION USING ERRCODE='55000',
      MESSAGE='Pilot writes are temporarily disabled';
  END IF;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;
GRANT USAGE ON SCHEMA public TO booking_executor;
GRANT USAGE ON SCHEMA public TO booking_api;
GRANT EXECUTE ON FUNCTION public.phase2a_weekly_hours_valid(jsonb) TO booking_executor;

-- Supabase manages the auth schema ACL. Read the verified JWT subject through
-- a postgres-owned, narrowly executable wrapper instead of granting the
-- application executor access to that schema.
CREATE FUNCTION phase2_private.current_auth_uid()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT auth.uid()
$function$;
REVOKE ALL ON FUNCTION phase2_private.current_auth_uid()
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.current_auth_uid() TO booking_executor;

-- Temporary CREATE is needed to transfer function ownership. It is revoked below.
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;

-- PostgreSQL requires UPDATE privilege for SELECT ... FOR SHARE. Keep that
-- privilege out of booking_executor and perform only these row locks as postgres.
CREATE FUNCTION phase2_private.lock_profile_by_id(p_profile_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  PERFORM 1 FROM public.profiles AS p
  WHERE p.id=p_profile_id
  FOR SHARE;
  RETURN FOUND;
END;
$function$;

CREATE FUNCTION phase2_private.lock_profile_by_slug(p_slug text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
BEGIN
  SELECT p.id INTO v_profile_id
  FROM public.profiles AS p
  WHERE p.slug=p_slug
  FOR SHARE;
  RETURN v_profile_id;
END;
$function$;

CREATE FUNCTION phase2_private.lock_service_rows(
  p_profile_id uuid,
  p_service_ids uuid[]
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE FUNCTION phase2_private.lock_customer(
  p_profile_id uuid,
  p_normalized_phone text,
  p_customer_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE TABLE public.customers (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL,
  name text NOT NULL CHECK (pg_catalog.length(pg_catalog.btrim(name)) > 0),
  normalized_phone text NOT NULL
    CHECK (normalized_phone ~ '^\+9725[0-9]{8}$'),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT customers_profile_id_fkey
    FOREIGN KEY (profile_id) REFERENCES public.profiles(id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT customers_profile_id_normalized_phone_key
    UNIQUE (profile_id, normalized_phone),
  CONSTRAINT customers_profile_id_id_key
    UNIQUE (profile_id, id)
);

-- Historical customer identity and price provenance are unknown. Do not backfill
-- either from current contact/service data. New booking functions fill both.
ALTER TABLE public.appointments
  ADD COLUMN customer_id uuid,
  ADD COLUMN price_snapshot numeric,
  ADD COLUMN cancelled_at timestamptz,
  ADD COLUMN cancelled_by text,
  ADD COLUMN cancellation_reason text,
  ADD CONSTRAINT appointments_profile_customer_fkey
    FOREIGN KEY (profile_id, customer_id)
    REFERENCES public.customers(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  ADD CONSTRAINT appointments_price_snapshot_nonnegative
    CHECK (price_snapshot IS NULL OR
      (price_snapshot >= 0
       AND price_snapshot <> 'NaN'::numeric
       AND price_snapshot <> 'Infinity'::numeric
       AND price_snapshot <> '-Infinity'::numeric)),
  ADD CONSTRAINT appointments_cancellation_actor_check
    CHECK (cancelled_by IS NULL OR cancelled_by IN ('customer','owner')),
  ADD CONSTRAINT appointments_cancellation_reason_length_check
    CHECK (cancellation_reason IS NULL OR pg_catalog.length(cancellation_reason) <= 500),
  ADD CONSTRAINT appointments_cancellation_metadata_check
    CHECK ((cancelled_at IS NULL AND cancelled_by IS NULL)
        OR (status='cancelled' AND cancelled_at IS NOT NULL AND cancelled_by IS NOT NULL)),
  ADD CONSTRAINT appointments_cancellation_reason_scope_check
    CHECK (cancellation_reason IS NULL OR
      (status='cancelled' AND cancelled_at IS NOT NULL AND cancelled_by IS NOT NULL));

ALTER TABLE public.services
  ADD CONSTRAINT services_price_finite_nonnegative CHECK (
    price >= 0
    AND price <> 'NaN'::numeric
    AND price <> 'Infinity'::numeric
    AND price <> '-Infinity'::numeric
  );

CREATE INDEX appointments_profile_customer_idx
  ON public.appointments (profile_id, customer_id);

ALTER TABLE public.customers ENABLE ROW LEVEL SECURITY;

CREATE POLICY phase2b_profiles_executor_select ON public.profiles
  FOR SELECT TO booking_executor USING (true);
CREATE POLICY phase2b_services_executor_select ON public.services
  FOR SELECT TO booking_executor USING (true);
CREATE POLICY phase2b_appointments_executor_select ON public.appointments
  FOR SELECT TO booking_executor USING (true);
CREATE POLICY phase2b_appointments_executor_insert ON public.appointments
  FOR INSERT TO booking_executor WITH CHECK (true);
CREATE POLICY phase2b_appointments_executor_update ON public.appointments
  FOR UPDATE TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY phase2b_customers_owner_select ON public.customers
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) = profile_id);
CREATE POLICY phase2b_customers_executor_select ON public.customers
  FOR SELECT TO booking_executor USING (true);
CREATE POLICY phase2b_customers_executor_insert ON public.customers
  FOR INSERT TO booking_executor WITH CHECK (true);

REVOKE ALL PRIVILEGES ON TABLE public.customers
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
DO $customer_column_revokes$
DECLARE
  v_columns text;
BEGIN
  SELECT pg_catalog.string_agg(pg_catalog.format('%I', a.attname), ', ' ORDER BY a.attnum)
  INTO v_columns
  FROM pg_catalog.pg_attribute AS a
  WHERE a.attrelid='public.customers'::regclass
    AND a.attnum > 0 AND NOT a.attisdropped;
  EXECUTE pg_catalog.format(
    'REVOKE SELECT (%1$s), INSERT (%1$s), UPDATE (%1$s), REFERENCES (%1$s) ON TABLE public.customers FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role',
    v_columns
  );
END;
$customer_column_revokes$;
GRANT SELECT ON public.customers TO authenticated;
GRANT SELECT ON public.profiles, public.services, public.appointments TO booking_executor;
GRANT SELECT, INSERT ON public.customers TO booking_executor;
GRANT INSERT (id, profile_id, service_id, customer_id, customer_name, customer_phone,
              start_time, end_time, status, duration_minutes_snapshot, price_snapshot)
  ON public.appointments TO booking_executor;
GRANT UPDATE (service_id, start_time, end_time, duration_minutes_snapshot, price_snapshot)
  ON public.appointments TO booking_executor;
GRANT UPDATE (status, cancelled_at, cancelled_by, cancellation_reason)
  ON public.appointments TO booking_executor;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE phase2_private.appointment_cancellation_tokens TO booking_executor;

-- Do not leave the broad Supabase service role as a direct appointment-table
-- back door after removing the Phase 2A trigger. Trusted booking uses booking_api
-- plus the narrow RPC; service_role is not used for appointment operations.
REVOKE ALL PRIVILEGES ON TABLE public.appointments FROM service_role;
DO $service_role_column_revokes$
DECLARE
  v_columns text;
BEGIN
  SELECT pg_catalog.string_agg(pg_catalog.format('%I', a.attname), ', ' ORDER BY a.attnum)
  INTO v_columns
  FROM pg_catalog.pg_attribute AS a
  WHERE a.attrelid='public.appointments'::regclass
    AND a.attnum > 0 AND NOT a.attisdropped;
  EXECUTE pg_catalog.format(
    'REVOKE SELECT (%1$s), INSERT (%1$s), UPDATE (%1$s), REFERENCES (%1$s) ON TABLE public.appointments FROM service_role',
    v_columns
  );
END;
$service_role_column_revokes$;

-- Discover the offsets from PostgreSQL's installed timezone rules around a local
-- wall-clock label. The search range is a probe window, not an assumed UTC offset.
-- Every candidate is round-tripped; a gap yields zero instants and a fold two.
CREATE FUNCTION phase2_private.resolve_jerusalem_label(
  p_local_label timestamp without time zone
)
RETURNS TABLE(candidate_instant timestamptz)
LANGUAGE sql
STABLE
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE FUNCTION phase2_private.resolve_opening_window(
  p_profile_id uuid,
  p_local_date date
)
RETURNS TABLE(
  result_code text,
  opening_local timestamp without time zone,
  closing_local timestamp without time zone,
  opening_instant timestamptz,
  closing_instant timestamptz,
  slot_interval integer
)
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE FUNCTION phase2_private.validate_slot(
  p_profile_id uuid,
  p_service_id uuid,
  p_start_at timestamptz,
  p_ignore_appointment_id uuid
)
RETURNS TABLE(
  result_code text,
  validated_end_at timestamptz,
  validated_duration integer,
  validated_price numeric
)
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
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
$function$;

-- Shared trusted insertion primitive. Public booking and future Smart Fill claims
-- call this function; no other code path creates appointments. A future trusted
-- caller may supply a customer ID, which is revalidated against the same business
-- and canonical contact key. Public RPCs never accept customer IDs.
CREATE FUNCTION phase2_private.create_appointment(
  p_profile_id uuid,
  p_service_id uuid,
  p_local_date date,
  p_local_start time without time zone,
  p_customer_name text,
  p_normalized_phone text,
  p_customer_id uuid DEFAULT NULL,
  p_cancellation_token_hash text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE FUNCTION public.public_booking_catalog(p_slug text)
RETURNS TABLE(
  business_name text,
  address text,
  gallery_urls text[],
  service_id uuid,
  service_name text,
  duration_minutes integer,
  price numeric,
  city text,
  customer_information text,
  cancellation_notice_hours integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug) = '' THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT p.business_name, p.address, p.gallery_urls,
      s.id, s.name, s.duration_minutes, s.price,
      p.city, p.customer_information, p.cancellation_notice_hours
  FROM public.profiles AS p
  JOIN public.services AS s ON s.profile_id = p.id AND s.is_active
  WHERE p.slug = p_slug
  ORDER BY s.name, s.id;
EXCEPTION WHEN OTHERS THEN
  -- A safe empty result is preferable to exposing database exception details.
  RETURN;
END;
$function$;

CREATE FUNCTION public.public_available_slots(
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
$function$;

-- Internal public-booking entry point. Only the trusted server role may execute
-- it after validating raw Israeli mobile input with the pinned parser.
CREATE FUNCTION public.booking_create(
  p_slug text,
  p_service_id uuid,
  p_local_date date,
  p_local_start time without time zone,
  p_customer_name text,
  p_normalized_phone text,
  p_cancellation_token_hash text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

-- Authenticated owners can book only inside their own business. Customer
-- resolution and all slot/snapshot checks stay in the shared private primitive.
CREATE FUNCTION public.owner_create_appointment(
  p_service_id uuid,
  p_local_date date,
  p_local_start time without time zone,
  p_customer_name text,
  p_normalized_phone text,
  p_cancellation_token_hash text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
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
$function$;

CREATE FUNCTION public.owner_transition_appointment(
  p_appointment_id uuid,
  p_to_status text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_current_status text;
  v_uid uuid := phase2_private.current_auth_uid();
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
$function$;

CREATE FUNCTION public.owner_reschedule_appointment(
  p_appointment_id uuid,
  p_service_id uuid,
  p_local_date date,
  p_local_start time without time zone
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_uid uuid := phase2_private.current_auth_uid();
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
    WHEN deadlock_detected THEN RETURN 'SLOT_CONFLICT';
    WHEN OTHERS THEN RETURN 'INTERNAL_ERROR';
  END;
END;
$function$;

CREATE FUNCTION public.customer_appointment_management(p_token_hash text)
RETURNS TABLE(
  business_name text,
  service_name text,
  start_time timestamptz,
  end_time timestamptz,
  status text,
  cancellation_notice_hours integer,
  cancellation_deadline timestamptz,
  can_cancel boolean
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

CREATE FUNCTION public.customer_cancel_appointment(
  p_token_hash text,
  p_reason text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
$function$;

-- Transfer all SECURITY DEFINER ownership to the dedicated non-login executor.
ALTER FUNCTION phase2_private.resolve_jerusalem_label(timestamp without time zone)
  OWNER TO booking_executor;
ALTER FUNCTION phase2_private.resolve_opening_window(uuid,date)
  OWNER TO booking_executor;
ALTER FUNCTION phase2_private.validate_slot(uuid,uuid,timestamptz,uuid)
  OWNER TO booking_executor;
ALTER FUNCTION phase2_private.create_appointment(uuid,uuid,date,time without time zone,text,text,uuid,text)
  OWNER TO booking_executor;
ALTER FUNCTION phase2_private.pilot_writes_enabled() OWNER TO booking_executor;
ALTER FUNCTION phase2_private.guard_pilot_writes() OWNER TO booking_executor;
ALTER FUNCTION public.consume_booking_rate_limit(text) OWNER TO booking_executor;
ALTER FUNCTION public.public_booking_catalog(text) OWNER TO booking_executor;
ALTER FUNCTION public.public_available_slots(text,uuid,date) OWNER TO booking_executor;
ALTER FUNCTION public.booking_create(text,uuid,date,time without time zone,text,text,text) OWNER TO booking_executor;
ALTER FUNCTION public.owner_create_appointment(uuid,date,time without time zone,text,text,text)
  OWNER TO booking_executor;
ALTER FUNCTION public.customer_appointment_management(text) OWNER TO booking_executor;
ALTER FUNCTION public.customer_cancel_appointment(text,text) OWNER TO booking_executor;
ALTER FUNCTION public.owner_transition_appointment(uuid,text) OWNER TO booking_executor;
ALTER FUNCTION public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)
  OWNER TO booking_executor;

-- Lock helpers remain postgres-owned; manage their ACLs as postgres, then
-- switch to the SECURITY DEFINER owner for its ACLs.
REVOKE ALL ON FUNCTION phase2_private.lock_profile_by_id(uuid)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.lock_profile_by_slug(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.lock_service_rows(uuid,uuid[])
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.lock_customer(uuid,text,uuid)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.lock_profile_by_id(uuid) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_profile_by_slug(text) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_service_rows(uuid,uuid[]) TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.lock_customer(uuid,text,uuid) TO booking_executor;
REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;
SET ROLE booking_executor;

-- New functions default to EXECUTE for PUBLIC. Revoke first, then grant each
-- exact operation to its intended role. Private helper schema remains unexposed.
REVOKE ALL ON FUNCTION phase2_private.resolve_jerusalem_label(timestamp without time zone)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.resolve_opening_window(uuid,date)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.validate_slot(uuid,uuid,timestamptz,uuid)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.create_appointment(uuid,uuid,date,time without time zone,text,text,uuid,text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.pilot_writes_enabled()
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.guard_pilot_writes()
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.public_booking_catalog(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.public_available_slots(text,uuid,date)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.booking_create(text,uuid,date,time without time zone,text,text,text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.consume_booking_rate_limit(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.owner_create_appointment(uuid,date,time without time zone,text,text,text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.customer_appointment_management(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.customer_cancel_appointment(text,text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.owner_transition_appointment(uuid,text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)
  FROM PUBLIC, anon, booking_api, service_role;

GRANT EXECUTE ON FUNCTION phase2_private.resolve_jerusalem_label(timestamp without time zone)
  TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.resolve_opening_window(uuid,date)
  TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.validate_slot(uuid,uuid,timestamptz,uuid)
  TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.create_appointment(uuid,uuid,date,time without time zone,text,text,uuid,text)
  TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.pilot_writes_enabled() TO booking_executor;
GRANT EXECUTE ON FUNCTION phase2_private.guard_pilot_writes() TO booking_executor, postgres;
GRANT EXECUTE ON FUNCTION public.public_booking_catalog(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.public_available_slots(text,uuid,date) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.booking_create(text,uuid,date,time without time zone,text,text,text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.consume_booking_rate_limit(text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.owner_create_appointment(uuid,date,time without time zone,text,text,text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_appointment_management(text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.customer_cancel_appointment(text,text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.owner_transition_appointment(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)
  TO authenticated;

RESET ROLE;
SET ROLE postgres;
REVOKE booking_executor FROM postgres;

-- Fail closed on effective ACLs for every application/custom role. The
-- supabase_ namespace is reserved for Supabase-managed internal roles; those
-- are a platform trust boundary, but receive a separate no-booking-mutation
-- audit below. The reviewed application allowlist is:
--   postgres: migration/table owner administrative authority;
--   booking_executor: function-owner privileges above, scoped by its RLS policies;
--   authenticated: owner SELECT only under auth.uid()-scoped RLS;
--   authenticator: trusted PostgREST gateway, which may assume anon/authenticated
--     but receives no direct mutation privilege of its own.
-- anon, service_role, booking_api and every non-platform role must have no
-- unexpected effective appointment/customer base-table privilege. Unknown
-- application/custom roles are not silently altered: the migration aborts and
-- names them for operator review. PostgreSQL's predefined NOLOGIN
-- pg_read_all_data/pg_write_all_data/pg_maintain roles remain capability roles;
-- non-platform membership paths to them are rejected below.
DO $effective_role_privilege_audit$
DECLARE
  v_role name;
  v_member name;
  v_granted_role name;
BEGIN
  FOR v_role IN
    SELECT r.rolname
    FROM pg_catalog.pg_roles AS r
    WHERE r.rolname NOT IN ('postgres','booking_executor','authenticated','authenticator')
      AND left(r.rolname, 9) <> 'supabase_'
      AND NOT r.rolsuper
      AND NOT (r.rolname IN ('pg_read_all_data','pg_write_all_data','pg_maintain')
               AND NOT r.rolcanlogin)
  LOOP
    IF has_table_privilege(v_role, 'public.appointments',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role, 'public.appointments',
         'SELECT,INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role, 'public.customers',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role, 'public.customers',
         'SELECT,INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role, 'phase2_private.appointment_cancellation_tokens',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_table_privilege(v_role, 'phase2_private.booking_rate_limits',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_table_privilege(v_role, 'phase2_private.pilot_control',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN') THEN
      RAISE EXCEPTION 'Phase 2B blocked: unexpected effective appointment/customer table or column privilege for role %; review grants and memberships, then rerun', v_role;
    END IF;
  END LOOP;

  -- Supabase-managed internal roles are a platform trust boundary, but must
  -- never receive direct/role-inherited booking mutation privileges.
  FOR v_role IN
    SELECT r.rolname FROM pg_catalog.pg_roles AS r
    WHERE left(r.rolname, 9) = 'supabase_' AND NOT r.rolsuper
  LOOP
    IF has_table_privilege(v_role,'public.profiles',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'public.profiles','INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role,'public.services',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'public.services','INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role,'public.appointments',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'public.appointments','INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role,'public.customers',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'public.customers','INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role,'phase2_private.appointment_cancellation_tokens',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'phase2_private.appointment_cancellation_tokens','INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role,'phase2_private.booking_rate_limits',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'phase2_private.booking_rate_limits','INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(v_role,'phase2_private.pilot_control',
         'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_any_column_privilege(v_role,'phase2_private.pilot_control','INSERT,UPDATE,REFERENCES') THEN
      RAISE EXCEPTION 'Phase 2B blocked: Supabase platform role % has booking mutation privileges', v_role;
    END IF;
  END LOOP;

  IF has_table_privilege('authenticated','public.appointments',
       'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
     OR has_any_column_privilege('authenticated','public.appointments',
       'INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('authenticated','public.customers',
       'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
     OR has_any_column_privilege('authenticated','public.customers',
       'INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('authenticator','public.appointments',
       'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
     OR has_any_column_privilege('authenticator','public.appointments',
       'INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('authenticator','public.customers',
       'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
     OR has_any_column_privilege('authenticator','public.customers',
       'INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B blocked: authenticated/authenticator has direct appointment/customer mutation privileges';
  END IF;

  -- Effective-privilege functions do not cover every NOINHERIT membership path
  -- that can be activated with SET ROLE. Inspect the complete transitive role
  -- graph, and reject memberships that can reach an executor or table-privileged
  -- role. PostgREST authenticator -> anon/authenticated is the sole gateway path
  -- allowed; it carries only the existing RLS-scoped read grants.
  WITH RECURSIVE role_paths(member_oid, granted_oid) AS (
    SELECT m.member, m.roleid
    FROM pg_catalog.pg_auth_members AS m
    UNION
    SELECT path.member_oid, m.roleid
    FROM role_paths AS path
    JOIN pg_catalog.pg_auth_members AS m ON m.member = path.granted_oid
  )
  SELECT member_role.rolname, granted_role.rolname
  INTO v_member, v_granted_role
  FROM role_paths AS path
  JOIN pg_catalog.pg_roles AS member_role ON member_role.oid = path.member_oid
  JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid = path.granted_oid
  WHERE member_role.rolname <> 'postgres'
    AND NOT (member_role.rolname='authenticator'
             AND granted_role.rolname IN ('anon','authenticated'))
    -- The exact authenticated connection was validated in phase2b_preflight;
    -- do not exempt any other cli_login_postgres session or role path.
    AND NOT (session_user='cli_login_postgres'
             AND current_user='postgres'
             AND member_role.rolname=session_user)
    AND NOT (
      left(member_role.rolname, 9) = 'supabase_'
      AND (
        left(granted_role.rolname, 9) = 'supabase_'
        OR left(granted_role.rolname, 3) = 'pg_'
        OR granted_role.rolname IN ('anon','authenticated','authenticator','service_role')
      )
    )
    AND (
      granted_role.rolname IN ('booking_executor','booking_api')
      OR has_table_privilege(granted_role.rolname, 'public.appointments',
           'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
      OR has_any_column_privilege(granted_role.rolname, 'public.appointments',
           'SELECT,INSERT,UPDATE,REFERENCES')
      OR has_table_privilege(granted_role.rolname, 'public.customers',
           'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
      OR has_any_column_privilege(granted_role.rolname, 'public.customers',
         'SELECT,INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(granted_role.rolname, 'phase2_private.appointment_cancellation_tokens',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_table_privilege(granted_role.rolname, 'phase2_private.booking_rate_limits',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
       OR has_table_privilege(granted_role.rolname, 'phase2_private.pilot_control',
         'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
    )
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Phase 2B blocked: role % can assume privilege-bearing role %; review membership path before cutover', v_member, v_granted_role;
  END IF;
END;
$effective_role_privilege_audit$;

-- Atomic cutover: protected functions, grants, RLS and constraints are all in
-- place before the old write barrier is removed. Direct app-role table writes
-- remain revoked; only SECURITY DEFINER functions owned by booking_executor can
-- mutate appointments/customers.
DROP TRIGGER phase2a_appointment_write_barrier ON public.appointments;
DROP FUNCTION public.phase2a_block_appointment_writes();

CREATE TRIGGER phase2b_pilot_write_gate_profiles
  BEFORE INSERT OR UPDATE OR DELETE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();
CREATE TRIGGER phase2b_pilot_write_gate_services
  BEFORE INSERT OR UPDATE OR DELETE ON public.services
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();
CREATE TRIGGER phase2b_pilot_write_gate_appointments
  BEFORE INSERT OR UPDATE OR DELETE ON public.appointments
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();
CREATE TRIGGER phase2b_pilot_write_gate_customers
  BEFORE INSERT OR UPDATE OR DELETE ON public.customers
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_pilot_writes();

DO $phase2b_final_assertions$
DECLARE
  v_unexpected_member name;
  v_granted_role name;
  v_grantor name;
  v_inherit_option boolean;
  v_set_option boolean;
  v_admin_option boolean;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
                 WHERE oid='public.customers'::regclass AND relrowsecurity) THEN
    RAISE EXCEPTION 'Phase 2B final check failed: customer RLS is not enabled';
  END IF;
  IF has_table_privilege('anon','public.appointments','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('anon','public.appointments','SELECT,INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('anon','public.customers','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('anon','public.customers','SELECT,INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: anon has base-table appointment/customer privileges';
  END IF;
  IF has_table_privilege('authenticated','public.appointments','INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('authenticated','public.appointments','INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('authenticated','public.customers','INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('authenticated','public.customers','INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: authenticated has direct appointment/customer mutation privileges';
  END IF;
  IF has_table_privilege('booking_api','public.appointments','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('booking_api','public.appointments','SELECT,INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('booking_api','public.customers','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('booking_api','public.customers','SELECT,INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: booking_api has base-table privileges';
  END IF;
  IF has_table_privilege('service_role','public.appointments','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('service_role','public.appointments','SELECT,INSERT,UPDATE,REFERENCES')
     OR has_table_privilege('service_role','public.customers','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('service_role','public.customers','SELECT,INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: service_role retains direct appointment/customer access';
  END IF;
  IF has_table_privilege('anon','phase2_private.appointment_cancellation_tokens','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('authenticated','phase2_private.appointment_cancellation_tokens','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('booking_api','phase2_private.appointment_cancellation_tokens','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('service_role','phase2_private.appointment_cancellation_tokens','SELECT,INSERT,UPDATE,DELETE,TRUNCATE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: a gateway/client role can access cancellation token storage';
  END IF;
  IF has_table_privilege('anon','phase2_private.booking_rate_limits','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('authenticated','phase2_private.booking_rate_limits','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('booking_api','phase2_private.booking_rate_limits','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('service_role','phase2_private.booking_rate_limits','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('anon','phase2_private.pilot_control','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('authenticated','phase2_private.pilot_control','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('booking_api','phase2_private.pilot_control','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_table_privilege('service_role','phase2_private.pilot_control','SELECT,INSERT,UPDATE,DELETE,TRUNCATE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: a non-executor role can access pilot/rate-limit state';
  END IF;
  IF pg_catalog.pg_has_role('anon','booking_executor','MEMBER')
     OR pg_catalog.pg_has_role('authenticated','booking_executor','MEMBER')
     OR pg_catalog.pg_has_role('booking_api','booking_executor','MEMBER')
     OR pg_catalog.pg_has_role('anon','booking_api','MEMBER')
     OR pg_catalog.pg_has_role('authenticated','booking_api','MEMBER') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: app roles can assume an internal booking role';
  END IF;
  -- Supabase records CREATEROLE's automatic creator membership under
  -- supabase_admin without SET. The isolated harness runs as a local superuser,
  -- whose equivalent row is granted by postgres with SET. Allow only these exact
  -- creator records; the local-superuser form cannot match managed production.
  SELECT member_role.rolname, granted_role.rolname, grantor_role.rolname,
         m.inherit_option, m.set_option, m.admin_option
  INTO v_unexpected_member, v_granted_role, v_grantor,
       v_inherit_option, v_set_option, v_admin_option
  FROM pg_catalog.pg_auth_members AS m
    JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid=m.roleid
    JOIN pg_catalog.pg_roles AS member_role ON member_role.oid=m.member
    JOIN pg_catalog.pg_roles AS grantor_role ON grantor_role.oid=m.grantor
  WHERE granted_role.rolname IN ('booking_executor','booking_api')
    AND NOT (
      (
        member_role.rolname='postgres'
        AND grantor_role.rolname='supabase_admin'
        AND NOT m.inherit_option AND NOT m.set_option AND m.admin_option
      )
      OR (
        member_role.rolname='postgres'
        AND grantor_role.rolname='postgres'
        AND NOT m.inherit_option AND m.set_option AND NOT m.admin_option
        AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles r
                    WHERE r.rolname='postgres' AND r.rolsuper)
      )
    )
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Phase 2B final check failed: role % is a member of % (grantor %, inherit %, set %, admin %)',
      v_unexpected_member, v_granted_role, v_grantor,
      v_inherit_option, v_set_option, v_admin_option;
  END IF;
    IF has_function_privilege('anon','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE')
      OR has_function_privilege('authenticated','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE')
      OR NOT has_function_privilege('booking_api','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE') THEN
      RAISE EXCEPTION 'Phase 2B final check failed: booking_create grants are not narrowly scoped (anon %, authenticated %, booking_api %)',
        has_function_privilege('anon','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE'),
        has_function_privilege('authenticated','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE'),
        has_function_privilege('booking_api','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE')
        USING DETAIL = pg_catalog.format('owner=%s acl=%s',
          (SELECT pg_catalog.pg_get_userbyid(p.proowner) FROM pg_catalog.pg_proc p
           JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public' AND p.proname='booking_create'),
          (SELECT p.proacl::text FROM pg_catalog.pg_proc p
           JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public' AND p.proname='booking_create'));
  END IF;
  IF NOT has_function_privilege('anon','public.public_booking_catalog(text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.public_booking_catalog(text)','EXECUTE')
     OR NOT has_function_privilege('anon','public.public_available_slots(text,uuid,date)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.public_available_slots(text,uuid,date)','EXECUTE')
     OR has_function_privilege('booking_api','public.public_booking_catalog(text)','EXECUTE')
     OR has_function_privilege('booking_api','public.public_available_slots(text,uuid,date)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: safe-read RPC grants are not narrowly scoped';
  END IF;
  IF NOT has_function_privilege('authenticated','public.owner_transition_appointment(uuid,text)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.owner_create_appointment(uuid,date,time without time zone,text,text,text)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)','EXECUTE')
     OR has_function_privilege('anon','public.owner_create_appointment(uuid,date,time without time zone,text,text,text)','EXECUTE')
     OR has_function_privilege('anon','public.owner_transition_appointment(uuid,text)','EXECUTE')
    OR has_function_privilege('anon','public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)','EXECUTE')
     OR has_function_privilege('booking_api','public.owner_create_appointment(uuid,date,time without time zone,text,text,text)','EXECUTE')
     OR has_function_privilege('booking_api','public.owner_transition_appointment(uuid,text)','EXECUTE')
    OR has_function_privilege('booking_api','public.owner_reschedule_appointment(uuid,uuid,date,time without time zone)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: owner mutation/booking grants are not narrowly scoped';
  END IF;
  IF has_function_privilege('anon','public.customer_appointment_management(text)','EXECUTE')
     OR has_function_privilege('anon','public.customer_cancel_appointment(text,text)','EXECUTE')
     OR has_function_privilege('authenticated','public.customer_appointment_management(text)','EXECUTE')
     OR has_function_privilege('authenticated','public.customer_cancel_appointment(text,text)','EXECUTE')
     OR NOT has_function_privilege('booking_api','public.customer_appointment_management(text)','EXECUTE')
     OR NOT has_function_privilege('booking_api','public.customer_cancel_appointment(text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: customer management RPC grants are not server-only';
  END IF;
  IF has_function_privilege('anon','public.consume_booking_rate_limit(text)','EXECUTE')
     OR has_function_privilege('authenticated','public.consume_booking_rate_limit(text)','EXECUTE')
     OR NOT has_function_privilege('booking_api','public.consume_booking_rate_limit(text)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: booking rate-limit RPC is not server-only';
  END IF;
  IF has_function_privilege('anon','phase2_private.resolve_jerusalem_label(timestamp without time zone)','EXECUTE')
     OR has_function_privilege('authenticated','phase2_private.resolve_jerusalem_label(timestamp without time zone)','EXECUTE')
     OR has_function_privilege('booking_api','phase2_private.resolve_jerusalem_label(timestamp without time zone)','EXECUTE')
     OR has_function_privilege('anon','phase2_private.current_auth_uid()','EXECUTE')
     OR has_function_privilege('authenticated','phase2_private.current_auth_uid()','EXECUTE')
     OR has_function_privilege('authenticator','phase2_private.current_auth_uid()','EXECUTE')
     OR has_function_privilege('booking_api','phase2_private.current_auth_uid()','EXECUTE')
     OR has_function_privilege('service_role','phase2_private.current_auth_uid()','EXECUTE')
     OR has_schema_privilege('booking_executor','auth','USAGE')
     OR NOT has_function_privilege('booking_executor','phase2_private.current_auth_uid()','EXECUTE')
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc AS p
       WHERE p.oid='phase2_private.current_auth_uid()'::regprocedure
         AND p.proowner='postgres'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) THEN
    RAISE EXCEPTION 'Phase 2B final check failed: internal helper execution is exposed';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    JOIN pg_catalog.pg_namespace AS n ON n.oid=p.pronamespace
    WHERE ((n.nspname='public' AND p.proname IN
              ('public_booking_catalog','public_available_slots','booking_create',
                'consume_booking_rate_limit',
                'owner_create_appointment','owner_transition_appointment','owner_reschedule_appointment',
                'customer_appointment_management','customer_cancel_appointment'))
          OR (n.nspname='phase2_private' AND p.proname IN
            ('resolve_jerusalem_label','resolve_opening_window','validate_slot',
             'create_appointment','pilot_writes_enabled','guard_pilot_writes')))
      AND pg_catalog.pg_get_userbyid(p.proowner) <> 'booking_executor'
  ) THEN
    RAISE EXCEPTION 'Phase 2B final check failed: a SECURITY DEFINER function owner is unexpected';
  END IF;
  IF pg_catalog.to_regnamespace('phase2_private') IS NULL
     OR has_schema_privilege('anon','phase2_private','USAGE')
     OR has_schema_privilege('authenticated','phase2_private','USAGE')
     OR has_schema_privilege('booking_api','phase2_private','USAGE') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: private helper schema is missing or exposed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t
             WHERE t.tgrelid='public.appointments'::regclass
               AND t.tgname='phase2a_appointment_write_barrier'
               AND NOT t.tgisinternal) THEN
    RAISE EXCEPTION 'Phase 2B final check failed: Phase 2A barrier remains after cutover';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
                 WHERE conrelid='public.appointments'::regclass
                   AND conname='appointments_no_overlap' AND contype='x') THEN
    RAISE EXCEPTION 'Phase 2B final check failed: Phase 2A exclusion constraint is missing';
  END IF;
  IF (SELECT count(*) FROM pg_catalog.pg_trigger
      WHERE tgname IN ('phase2b_pilot_write_gate_profiles','phase2b_pilot_write_gate_services',
                       'phase2b_pilot_write_gate_appointments','phase2b_pilot_write_gate_customers')
        AND NOT tgisinternal) <> 4
     OR (SELECT writes_enabled FROM phase2_private.pilot_control WHERE singleton) THEN
    RAISE EXCEPTION 'Phase 2B final check failed: pilot write gate is missing or not closed';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles
             WHERE rolname='booking_executor'
               AND (rolcanlogin OR rolsuper OR rolbypassrls))
     OR EXISTS (SELECT 1 FROM pg_catalog.pg_roles
                WHERE rolname='booking_api'
                  AND (NOT rolcanlogin OR rolsuper OR rolbypassrls)) THEN
    RAISE EXCEPTION 'Phase 2B final check failed: booking roles have unsafe role attributes';
  END IF;
END;
$phase2b_final_assertions$;

COMMIT;
