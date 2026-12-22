-- Expose the existing cancellation notice setting for informed public consent.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

-- Match the existing deployment's temporary role-assignment pattern. No role
-- additional membership persists after this transaction, including on failure/rollback.
DO $preflight$
DECLARE
  v_catalog_oid oid := pg_catalog.to_regprocedure('public.public_booking_catalog(text)');
  v_catalog_definition text;
  v_catalog_result text;
  v_expected_executor_membership boolean;
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Public booking policy migration requires postgres';
  END IF;
  IF to_regclass('public.profiles') IS NULL
     OR to_regclass('public.services') IS NULL
     OR to_regrole('booking_executor') IS NULL
     OR to_regrole('booking_api') IS NULL
     OR to_regrole('supabase_admin') IS NULL
     OR v_catalog_oid IS NULL THEN
    RAISE EXCEPTION 'Public booking policy migration blocked: expected profile, service, booking roles, or catalog RPC is missing';
  END IF;
  IF pg_catalog.pg_get_function_result(v_catalog_oid)
       <> 'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text)' THEN
    RAISE EXCEPTION 'Public booking policy migration blocked: catalog RPC is not the expected Customer Information predecessor';
  END IF;
  SELECT pg_catalog.pg_get_functiondef(v_catalog_oid)
    INTO v_catalog_definition;
  IF NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc AS p
       WHERE p.oid = v_catalog_oid
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     )
     OR v_catalog_definition !~* 'p\.city'
     OR v_catalog_definition !~* 'p\.customer_information'
     OR v_catalog_definition !~* 's\.is_active'
     OR v_catalog_definition !~* 's\.profile_id\s*=\s*p\.id'
     OR v_catalog_definition !~* 'p\.slug\s*=\s*p_slug'
     OR NOT has_function_privilege('anon', v_catalog_oid, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_catalog_oid, 'EXECUTE')
     OR has_function_privilege('booking_api', v_catalog_oid, 'EXECUTE')
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc AS p
       CROSS JOIN LATERAL pg_catalog.aclexplode(
         COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
       ) AS acl
       WHERE p.oid = v_catalog_oid AND acl.grantee = 0
         AND acl.privilege_type = 'EXECUTE'
     ) THEN
    RAISE EXCEPTION 'Public booking policy migration blocked: catalog security, filters, owner, or grants differ from the expected baseline';
  END IF;
  IF NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_attribute AS a
       WHERE a.attrelid = 'public.profiles'::regclass
         AND a.attname = 'cancellation_notice_hours'
         AND a.atttypid = 'integer'::regtype
         AND a.attnotnull
         AND NOT a.attisdropped
         AND pg_catalog.pg_get_expr((
           SELECT d.adbin FROM pg_catalog.pg_attrdef AS d
           WHERE d.adrelid = a.attrelid AND d.adnum = a.attnum
         ), a.attrelid) = '24'
     )
     OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_constraint AS c
       WHERE c.conrelid = 'public.profiles'::regclass
         AND c.conname = 'profiles_cancellation_notice_hours_check'
         AND c.contype = 'c'
         AND c.convalidated
         AND pg_catalog.pg_get_constraintdef(c.oid, true)
           ~* 'cancellation_notice_hours\s*>=\s*0.*cancellation_notice_hours\s*<=\s*720|cancellation_notice_hours\s+between\s+0\s+and\s+720'
     )
     OR NOT has_column_privilege('booking_executor', 'public.profiles',
           'cancellation_notice_hours', 'SELECT')
     OR NOT has_table_privilege('booking_executor', 'public.profiles', 'SELECT')
     OR NOT has_table_privilege('booking_executor', 'public.services', 'SELECT')
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_class AS c
       WHERE c.oid = 'public.profiles'::regclass
         AND c.relrowsecurity
     )
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_policies AS p
       WHERE p.schemaname = 'public'
         AND p.tablename = 'profiles'
         AND p.policyname = 'phase2b_profiles_executor_select'
         AND p.cmd = 'SELECT'
         AND p.roles @> ARRAY['booking_executor']::name[]
         AND p.qual = 'true'
     ) THEN
    RAISE EXCEPTION 'Public booking policy migration blocked: cancellation policy column, constraints, or executor read boundary differ';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_executor' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_roles
       WHERE rolname = 'booking_api' AND rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
     ) OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     THEN
    RAISE EXCEPTION 'Public booking policy migration blocked: booking role attributes or temporary privilege state differ';
  END IF;
  SELECT count(*) = 1 AND COALESCE(bool_or(
    parent.rolname = 'booking_executor'
    AND member.rolname = 'postgres'
    AND grantor.rolname = 'supabase_admin'
    AND m.admin_option
    AND NOT m.inherit_option
    AND NOT m.set_option
  ), false)
  INTO v_expected_executor_membership
  FROM pg_catalog.pg_auth_members AS m
  JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
  JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
  JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
  WHERE parent.rolname = 'booking_executor';
  IF NOT v_expected_executor_membership
     AND NOT (
       (SELECT r.rolsuper FROM pg_catalog.pg_roles AS r WHERE r.rolname = 'postgres')
       AND NOT EXISTS (
         SELECT 1
         FROM pg_catalog.pg_auth_members AS m
         WHERE m.roleid = 'booking_executor'::regrole
       )
     ) THEN
    RAISE EXCEPTION 'Public booking policy migration blocked: booking_executor membership differs from the managed baseline';
  END IF;
END;
$preflight$;
-- The existing supabase_admin grant (ADMIN true, INHERIT/SET false) is retained.
-- This separate self-grant exists only inside this transaction.
GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public TO booking_executor;

-- PostgreSQL requires recreation to extend a TABLE return type. Keep the existing
-- catalog filtering, function owner, search path and execute grants exactly intact.
DROP FUNCTION public.public_booking_catalog(text);
CREATE FUNCTION public.public_booking_catalog(p_slug text)
RETURNS TABLE(
  business_name text, address text, gallery_urls text[], service_id uuid,
  service_name text, duration_minutes integer, price numeric,
  city text, customer_information text, cancellation_notice_hours integer
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug) = '' THEN RETURN; END IF;
  RETURN QUERY
  SELECT p.business_name, p.address, p.gallery_urls,
         s.id, s.name, s.duration_minutes, s.price,
         p.city, p.customer_information, p.cancellation_notice_hours
  FROM public.profiles AS p
  JOIN public.services AS s ON s.profile_id = p.id AND s.is_active
  WHERE p.slug = p_slug
  ORDER BY s.name, s.id;
EXCEPTION WHEN OTHERS THEN RETURN;
END;
$function$;
ALTER FUNCTION public.public_booking_catalog(text) OWNER TO booking_executor;
REVOKE CREATE ON SCHEMA public FROM booking_executor;
REVOKE ALL ON FUNCTION public.public_booking_catalog(text) FROM PUBLIC, anon, authenticated, booking_api;
GRANT EXECUTE ON FUNCTION public.public_booking_catalog(text) TO anon, authenticated;
REVOKE booking_executor FROM postgres GRANTED BY postgres;

DO $verify$
BEGIN
  IF has_schema_privilege('booking_executor','public','CREATE')
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_auth_members AS m
       JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
       JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
       JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
       WHERE parent.rolname = 'booking_executor'
         AND member.rolname = 'postgres'
         AND grantor.rolname = 'postgres'
     )
     OR pg_catalog.pg_get_function_result('public.public_booking_catalog(text)'::regprocedure)
       <> 'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text, cancellation_notice_hours integer)'
     OR NOT has_function_privilege('anon', 'public.public_booking_catalog(text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.public_booking_catalog(text)', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.public_booking_catalog(text)', 'EXECUTE')
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc AS p
       WHERE p.oid = 'public.public_booking_catalog(text)'::regprocedure
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     )
     OR NOT (
       (
         SELECT count(*) = 1 AND COALESCE(bool_or(
           parent.rolname = 'booking_executor'
           AND member.rolname = 'postgres'
           AND grantor.rolname = 'supabase_admin'
           AND m.admin_option
           AND NOT m.inherit_option
           AND NOT m.set_option
         ), false)
         FROM pg_catalog.pg_auth_members AS m
         JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
         JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
         JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
         WHERE parent.rolname = 'booking_executor'
       )
       OR (
         (SELECT r.rolsuper FROM pg_catalog.pg_roles AS r WHERE r.rolname = 'postgres')
         AND NOT EXISTS (
           SELECT 1 FROM pg_catalog.pg_auth_members AS m
           WHERE m.roleid = 'booking_executor'::regrole
         )
       )
     ) THEN
    RAISE EXCEPTION 'Temporary migration privileges were not removed';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;
