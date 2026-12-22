-- READ ONLY. Run only after independently verifying project ref
-- xcydfltaqgqlfwmhdssd in the Supabase control plane.
-- PostgreSQL catalogs do not expose a trustworthy Supabase project ref.
-- Never execute this file as SQL; this is a catalog query only.

SELECT
  'xcydfltaqgqlfwmhdssd'::text AS expected_staging_project_ref,
  'VERIFY THIS REF IN THE CONTROL PLANE; SQL CANNOT PROVE IT'::text AS project_identity_gate,
  current_database() AS database_name,
  current_user AS current_role,
  session_user AS session_role,
  current_setting('server_version') AS server_version,
  current_setting('server_version_num') AS server_version_num,
  current_setting('transaction_read_only') AS transaction_read_only,
  to_regclass('auth.users') IS NOT NULL AS managed_auth_users_relation_present,
  to_regprocedure('auth.uid()') IS NOT NULL AS managed_auth_uid_present,
  CASE
    WHEN to_regrole('postgres') IS NULL OR to_regnamespace('auth') IS NULL THEN false
    ELSE has_schema_privilege('postgres', 'auth', 'USAGE')
  END AS postgres_has_managed_auth_schema_usage,
  CASE
    WHEN to_regrole('postgres') IS NULL OR to_regprocedure('auth.uid()') IS NULL THEN false
    ELSE has_function_privilege('postgres', 'auth.uid()', 'EXECUTE')
  END AS postgres_can_execute_managed_auth_uid,
  CASE
    WHEN to_regrole('postgres') IS NULL OR to_regclass('auth.users') IS NULL THEN false
    ELSE has_table_privilege('postgres', 'auth.users', 'REFERENCES')
  END AS postgres_can_reference_managed_auth_users,
  to_regnamespace('storage') IS NOT NULL AS managed_storage_schema_present,
  to_regnamespace('phase2_private') IS NOT NULL AS phase2_private_already_present,
  CASE
    WHEN to_regrole('supabase_admin') IS NULL THEN false
    ELSE pg_has_role(session_user, 'supabase_admin', 'SET')
  END AS session_can_set_supabase_admin;

SELECT
  required.role_name,
  roles.oid IS NOT NULL AS present,
  roles.rolcanlogin AS can_login,
  roles.rolsuper AS superuser,
  roles.rolinherit AS inherits_privileges,
  roles.rolcreatedb AS can_create_database,
  roles.rolcreaterole AS can_create_roles,
  roles.rolreplication AS replication,
  roles.rolbypassrls AS bypasses_rls,
  roles.rolconnlimit AS connection_limit,
  roles.rolvaliduntil AS valid_until
FROM (VALUES ('postgres'), ('supabase_admin'), ('booking_api'), ('booking_executor'))
  AS required(role_name)
LEFT JOIN pg_catalog.pg_roles AS roles ON roles.rolname = required.role_name
ORDER BY required.role_name;

SELECT
  granted.rolname AS granted_role,
  member.rolname AS member_role,
  grantor.rolname AS grantor_role,
  membership.admin_option,
  membership.inherit_option,
  membership.set_option
FROM pg_catalog.pg_auth_members AS membership
JOIN pg_catalog.pg_roles AS granted ON granted.oid = membership.roleid
JOIN pg_catalog.pg_roles AS member ON member.oid = membership.member
JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = membership.grantor
WHERE granted.rolname IN ('booking_api', 'booking_executor')
   OR member.rolname IN ('booking_api', 'booking_executor')
ORDER BY granted.rolname, member.rolname;

SELECT
  current_setting('server_version') AS server_version,
  available.default_version AS btree_gist_available_default_version,
  installed.extversion AS btree_gist_installed_version,
  extension_schema.nspname AS btree_gist_schema,
  pg_catalog.pg_get_userbyid(installed.extowner) AS btree_gist_owner,
  extensions_schema.nspowner::regrole AS extensions_schema_owner,
  CASE
    WHEN to_regrole('supabase_admin') IS NULL
      OR to_regnamespace('extensions') IS NULL THEN false
    ELSE has_database_privilege('supabase_admin', current_database(), 'CREATE')
      AND has_schema_privilege('supabase_admin', 'extensions', 'CREATE')
  END AS supabase_admin_can_create_extension,
  CASE
    WHEN to_regnamespace('extensions') IS NULL
      OR to_regrole('booking_executor') IS NULL THEN false
    ELSE has_schema_privilege('booking_executor', 'extensions', 'USAGE')
  END AS booking_executor_has_extensions_usage
FROM (VALUES (1)) AS seed(dummy)
LEFT JOIN pg_catalog.pg_available_extensions AS available
  ON available.name = 'btree_gist'
LEFT JOIN pg_catalog.pg_extension AS installed
  ON installed.extname = 'btree_gist'
LEFT JOIN pg_catalog.pg_namespace AS extension_schema
  ON extension_schema.oid = installed.extnamespace
LEFT JOIN pg_catalog.pg_namespace AS extensions_schema
  ON extensions_schema.nspname = 'extensions';