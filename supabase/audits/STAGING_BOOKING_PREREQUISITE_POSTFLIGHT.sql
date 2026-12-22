-- READ ONLY. Run after prerequisite setup and again after the sanitized
-- baseline plus six migrations. Verify the project ref independently in the
-- Supabase control plane; PostgreSQL cannot prove it.

SELECT
  'xcydfltaqgqlfwmhdssd'::text AS expected_staging_project_ref,
  current_database() AS database_name,
  current_user AS current_role,
  session_user AS session_role,
  current_setting('server_version') AS server_version,
  current_setting('server_version_num') AS server_version_num,
  to_regclass('auth.users') IS NOT NULL AS managed_auth_users_relation_present,
  to_regprocedure('auth.uid()') IS NOT NULL AS managed_auth_uid_present,
  has_schema_privilege('postgres', 'auth', 'USAGE') AS postgres_has_managed_auth_schema_usage,
  has_function_privilege('postgres', 'auth.uid()', 'EXECUTE') AS postgres_can_execute_managed_auth_uid,
  has_table_privilege('postgres', 'auth.users', 'REFERENCES') AS postgres_can_reference_managed_auth_users,
  to_regnamespace('storage') IS NOT NULL AS managed_storage_schema_present,
  to_regnamespace('phase2_private') IS NOT NULL AS phase2_private_present;

SELECT
  required.role_name,
  roles.oid IS NOT NULL AS present,
  CASE required.role_name
    WHEN 'booking_api' THEN roles.rolcanlogin
    ELSE NOT roles.rolcanlogin
  END AS login_mode_matches,
  NOT roles.rolsuper AS not_superuser,
  NOT roles.rolinherit AS noinherit,
  NOT roles.rolcreatedb AS cannot_create_database,
  NOT roles.rolcreaterole AS cannot_create_roles,
  NOT roles.rolreplication AS no_replication,
  NOT roles.rolbypassrls AS does_not_bypass_rls,
  roles.rolconnlimit = -1 AS unlimited_connection_limit,
  roles.rolvaliduntil IS NULL AS no_role_expiration
FROM (VALUES ('booking_api'), ('booking_executor')) AS required(role_name)
LEFT JOIN pg_catalog.pg_roles AS roles ON roles.rolname = required.role_name
ORDER BY required.role_name;

SELECT
  granted.rolname AS granted_role,
  member.rolname AS member_role,
  grantor.rolname AS grantor_role,
  membership.admin_option,
  membership.inherit_option,
  membership.set_option,
  membership.admin_option
    AND NOT membership.inherit_option
    AND NOT membership.set_option
    AND grantor.rolname = 'supabase_admin' AS production_membership_shape
FROM pg_catalog.pg_auth_members AS membership
JOIN pg_catalog.pg_roles AS granted ON granted.oid = membership.roleid
JOIN pg_catalog.pg_roles AS member ON member.oid = membership.member
JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = membership.grantor
WHERE granted.rolname IN ('booking_api', 'booking_executor')
   OR member.rolname IN ('booking_api', 'booking_executor')
ORDER BY granted.rolname, member.rolname;

SELECT
  extension.extname,
  extension.extversion,
  namespace.nspname AS extension_schema,
  pg_catalog.pg_get_userbyid(extension.extowner) AS extension_owner,
  extension.extversion = '1.7'
    AND namespace.nspname = 'extensions'
    AND extension.extowner IN ('postgres'::regrole, 'supabase_admin'::regrole)
    AS production_extension_shape,
  available.default_version AS currently_available_default_version,
  namespace.nspowner::regrole AS extensions_schema_owner,
  has_database_privilege('postgres', current_database(), 'CREATE')
    AS postgres_database_create,
  has_schema_privilege('postgres', 'extensions', 'CREATE')
    AS postgres_extensions_create,
  has_schema_privilege('booking_executor', 'extensions', 'USAGE')
    AS booking_executor_extensions_usage
FROM pg_catalog.pg_extension AS extension
JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = extension.extnamespace
LEFT JOIN pg_catalog.pg_available_extensions AS available
  ON available.name = extension.extname
WHERE extension.extname = 'btree_gist';