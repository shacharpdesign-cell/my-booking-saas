-- STAGING-ONLY PREREQUISITE SETUP; do not run against Production.
-- Before execution, verify project ref xcydfltaqgqlfwmhdssd in the trusted
-- Supabase control plane. PostgreSQL cannot prove its own Supabase project ref.
-- Run as an actual supabase_admin session on PostgreSQL 17.11. The script
-- refuses other roles/versions rather than changing the recorded grantor.
-- No passwords are set or copied. Configure a new Staging credential separately
-- through the approved secret workflow; this file never handles credentials.
-- This file does not create phase2_private; the sanitized baseline owns that.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $preflight$
DECLARE
  v_admin pg_catalog.pg_roles%ROWTYPE;
  v_extensions_owner oid;
BEGIN
  IF current_database() <> 'postgres' THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: unexpected database name';
  END IF;
  IF current_setting('server_version_num') <> '170011' THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: PostgreSQL 17.11 is required';
  END IF;
  IF current_user <> 'supabase_admin' OR session_user <> 'supabase_admin' THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: connect as the verified supabase_admin session so role grantor ownership is preserved';
  END IF;
  IF current_setting('transaction_read_only') <> 'off' THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: transaction is read-only';
  END IF;
  IF to_regclass('auth.users') IS NULL OR to_regprocedure('auth.uid()') IS NULL
     OR to_regnamespace('storage') IS NULL THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: expected managed Auth/Storage is unavailable';
  END IF;
  IF NOT has_schema_privilege('postgres', 'auth', 'USAGE')
     OR NOT has_function_privilege('postgres', 'auth.uid()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: managed postgres lacks existing Auth UID access required by the forward migrations';
  END IF;
  IF NOT has_table_privilege('postgres', 'auth.users', 'REFERENCES') THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: managed postgres lacks existing REFERENCES on auth.users required by the Admin migration';
  END IF;
  IF to_regrole('postgres') IS NULL THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: managed postgres role is missing';
  END IF;

  SELECT * INTO v_admin
  FROM pg_catalog.pg_roles
  WHERE rolname = 'supabase_admin';
  IF NOT FOUND OR (NOT v_admin.rolsuper AND NOT v_admin.rolcreaterole) THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: supabase_admin lacks role-creation capability';
  END IF;
  IF NOT has_database_privilege('supabase_admin', current_database(), 'CREATE') THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: supabase_admin lacks database CREATE';
  END IF;

  SELECT nspowner INTO v_extensions_owner
  FROM pg_catalog.pg_namespace
  WHERE nspname = 'extensions';
  IF NOT FOUND OR v_extensions_owner <> 'supabase_admin'::regrole
     OR NOT has_schema_privilege('supabase_admin', 'extensions', 'CREATE') THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: managed extensions schema/owner/CREATE permission differs from Production';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_available_extensions
    WHERE name = 'btree_gist' AND default_version = '1.7'
  ) THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: btree_gist 1.7 is unavailable on this PostgreSQL installation';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles AS role
    WHERE role.rolname IN ('booking_api', 'booking_executor')
      AND (
        role.rolsuper
        OR role.rolinherit
        OR role.rolcreatedb
        OR role.rolcreaterole
        OR role.rolreplication
        OR role.rolbypassrls
        OR role.rolconnlimit <> -1
        OR role.rolvaliduntil IS NOT NULL
        OR (role.rolname = 'booking_api' AND NOT role.rolcanlogin)
        OR (role.rolname = 'booking_executor' AND role.rolcanlogin)
      )
  ) THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: an existing booking role has unexpected attributes; reconcile manually';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_extension AS extension
    JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = extension.extnamespace
    WHERE extension.extname = 'btree_gist'
      AND (extension.extversion <> '1.7'
        OR namespace.nspname <> 'extensions'
        OR extension.extowner <> 'supabase_admin'::regrole)
  ) THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: installed btree_gist version/schema/owner differs from Production';
  END IF;
END;
$preflight$;

DO $setup_roles$
DECLARE
  v_role_name text;
  v_role_oid oid;
  v_expected_membership_count integer;
  v_actual_membership_count integer;
BEGIN
  IF pg_catalog.to_regrole('booking_api') IS NULL THEN
    EXECUTE 'CREATE ROLE booking_api LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT -1';
  END IF;
  IF pg_catalog.to_regrole('booking_executor') IS NULL THEN
    EXECUTE 'CREATE ROLE booking_executor NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS CONNECTION LIMIT -1';
  END IF;

  FOREACH v_role_name IN ARRAY ARRAY['booking_api', 'booking_executor'] LOOP
    v_role_oid := pg_catalog.to_regrole(v_role_name);
    SELECT count(*) INTO v_actual_membership_count
    FROM pg_catalog.pg_auth_members AS membership
    WHERE membership.roleid = v_role_oid OR membership.member = v_role_oid;

    SELECT count(*) INTO v_expected_membership_count
    FROM pg_catalog.pg_auth_members AS membership
    JOIN pg_catalog.pg_roles AS granted ON granted.oid = membership.roleid
    JOIN pg_catalog.pg_roles AS member ON member.oid = membership.member
    JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = membership.grantor
    WHERE granted.rolname = v_role_name
      AND member.rolname = 'postgres'
      AND grantor.rolname = 'supabase_admin'
      AND membership.admin_option
      AND NOT membership.inherit_option
      AND NOT membership.set_option;

    IF v_actual_membership_count > 1
       OR (v_actual_membership_count = 1 AND v_expected_membership_count <> 1) THEN
      RAISE EXCEPTION 'Staging prerequisite setup blocked: unexpected membership graph for %', v_role_name;
    END IF;

    IF v_actual_membership_count = 0 THEN
      EXECUTE format(
        'GRANT %I TO postgres WITH ADMIN TRUE, INHERIT FALSE, SET FALSE',
        v_role_name
      );
    END IF;
  END LOOP;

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
    RAISE EXCEPTION 'Staging prerequisite setup blocked: resulting role membership state differs from the verified Production state';
  END IF;
END;
$setup_roles$;

DO $setup_extension$
BEGIN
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
      AND extension.extowner = 'supabase_admin'::regrole
  ) THEN
    RAISE EXCEPTION 'Staging prerequisite setup blocked: btree_gist postcondition failed';
  END IF;
END;
$setup_extension$;

COMMIT;