-- STAGING-ONLY POSTGRES-OPERATOR SETUP FOR POSTGRESQL 17.11.
-- Run as the verified managed postgres login. It has CREATEROLE and no SUPERUSER/BYPASSRLS.
-- Role creation by postgres automatically creates persistent memberships granted by the
-- bootstrap superuser. No broad persistent grant or role impersonation is needed.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $preflight$
BEGIN
  IF current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: unexpected database name';
  END IF;
  IF current_setting('server_version_num') <> '170011' THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: PostgreSQL 17.11 is required';
  END IF;
  IF current_user <> 'postgres' OR session_user <> 'postgres' THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: run as the database postgres login';
  END IF;
  IF current_setting('transaction_read_only') <> 'off' THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: transaction is read-only';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'postgres'
      AND rolcanlogin AND NOT rolsuper AND rolcreaterole
      AND rolbypassrls AND rolinherit
  ) THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: postgres role attributes differ';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'supabase_admin' AND rolsuper
  ) THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: bootstrap supabase_admin role is missing';
  END IF;

  IF pg_catalog.to_regnamespace('auth') IS NULL
     OR pg_catalog.to_regclass('auth.users') IS NULL
     OR pg_catalog.to_regprocedure('auth.uid()') IS NULL
     OR pg_catalog.to_regnamespace('storage') IS NULL
     OR pg_catalog.to_regnamespace('extensions') IS NULL
     OR pg_catalog.to_regnamespace('public') IS NULL THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: required managed schemas or Auth objects are missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_namespace
    WHERE nspname = 'public'
      AND (
        nspowner = 'postgres'::regrole
        OR pg_catalog.pg_get_userbyid(nspowner) = 'pg_database_owner'
      )
  ) OR NOT pg_catalog.has_schema_privilege('postgres', 'public', 'USAGE')
     OR NOT pg_catalog.has_schema_privilege('postgres', 'public', 'CREATE') THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: public ownership/effective privileges differ';
  END IF;

  IF NOT pg_catalog.has_schema_privilege('postgres', 'auth', 'USAGE')
     OR NOT pg_catalog.has_function_privilege('postgres', 'auth.uid()', 'EXECUTE')
     OR NOT pg_catalog.has_table_privilege('postgres', 'auth.users', 'REFERENCES') THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: postgres lacks verified managed Auth prerequisites';
  END IF;
END;
$preflight$;

DO $setup_roles$
BEGIN
  IF pg_catalog.to_regrole('booking_api') IS NULL THEN
    EXECUTE 'CREATE ROLE booking_api LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT -1';
  END IF;
  IF pg_catalog.to_regrole('booking_executor') IS NULL THEN
    EXECUTE 'CREATE ROLE booking_executor NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT -1';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles AS role
    WHERE role.rolname IN ('booking_api', 'booking_executor')
      AND (
        role.rolsuper OR role.rolinherit OR role.rolcreatedb
        OR role.rolcreaterole OR role.rolreplication OR role.rolbypassrls
        OR role.rolconnlimit <> -1 OR role.rolvaliduntil IS NOT NULL
        OR (role.rolname = 'booking_api' AND NOT role.rolcanlogin)
        OR (role.rolname = 'booking_executor' AND role.rolcanlogin)
      )
  ) THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: existing booking role attributes differ';
  END IF;
END;
$setup_roles$;

DO $validate_memberships$
DECLARE
  v_membership_count integer;
BEGIN
  SELECT count(*) INTO v_membership_count
  FROM pg_catalog.pg_auth_members AS membership
  JOIN pg_catalog.pg_roles AS granted ON granted.oid = membership.roleid
  JOIN pg_catalog.pg_roles AS member ON member.oid = membership.member
  JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = membership.grantor
  WHERE granted.rolname IN ('booking_api', 'booking_executor')
     OR member.rolname IN ('booking_api', 'booking_executor');

  IF v_membership_count <> 2 THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: expected exactly two automatic booking-role memberships';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_auth_members AS membership
    JOIN pg_catalog.pg_roles AS granted ON granted.oid = membership.roleid
    JOIN pg_catalog.pg_roles AS member ON member.oid = membership.member
    JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = membership.grantor
    WHERE granted.rolname IN ('booking_api', 'booking_executor')
       OR member.rolname IN ('booking_api', 'booking_executor')
    GROUP BY granted.rolname, member.rolname, grantor.rolname,
             membership.admin_option, membership.inherit_option, membership.set_option
    HAVING granted.rolname NOT IN ('booking_api', 'booking_executor')
       OR member.rolname <> 'postgres'
       OR grantor.rolname <> 'supabase_admin'
       OR NOT membership.admin_option
       OR membership.inherit_option
       OR membership.set_option
  ) THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: booking-role membership graph differs';
  END IF;
END;
$validate_memberships$;

DO $setup_extension$
BEGIN
  IF pg_catalog.to_regnamespace('extensions') IS NULL THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: extensions schema is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_extension WHERE extname = 'btree_gist'
  ) THEN
    EXECUTE 'CREATE EXTENSION btree_gist WITH SCHEMA extensions';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_extension AS extension
    JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = extension.extnamespace
    WHERE extension.extname = 'btree_gist'
      AND extension.extversion = '1.7'
      AND namespace.nspname = 'extensions'
      AND extension.extowner IN ('postgres'::regrole, 'supabase_admin'::regrole)
  ) THEN
    RAISE EXCEPTION 'Postgres-only setup blocked: btree_gist placement/owner differs';
  END IF;
END;
$setup_extension$;

COMMIT;
