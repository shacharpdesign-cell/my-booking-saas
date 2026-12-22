-- Read-only SQL Editor identity and privilege preflight.
-- Execute this before the nine-section inventory.
-- It reads catalog metadata only. It never reads application rows or migration history.

SELECT
  'identity_preflight'::text AS section,
  current_database()::text AS database_name,
  current_user::text AS executing_role,
  session_user::text AS session_role,
  pg_catalog.current_setting('server_version')::text AS server_version,
  pg_catalog.current_setting('server_version_num')::text AS server_version_num,
  role_flags.rolsuper AS is_superuser,
  role_flags.rolbypassrls AS bypasses_rls,
  pg_catalog.has_database_privilege(current_user,
    current_database(), 'CREATE') AS can_create_schemas,
  pg_catalog.has_database_privilege(current_user,
    current_database(), 'TEMP') AS can_create_temp_objects,
  CASE WHEN pg_catalog.current_setting('server_version_num')::integer >= 160000
       THEN 'SUPPORTED'
       ELSE 'UNSUPPORTED' END AS postgres_version_gate
FROM pg_catalog.pg_roles AS role_flags
WHERE role_flags.rolname = current_user;

SELECT
  n.nspname AS schema_name,
  pg_catalog.has_schema_privilege(current_user, n.oid, 'CREATE') AS can_create_objects,
  pg_catalog.has_schema_privilege(current_user, n.oid, 'USAGE') AS can_use_schema
FROM pg_catalog.pg_namespace AS n
WHERE n.nspname IN ('public', 'phase2_private', 'auth', 'supabase_migrations')
ORDER BY n.nspname;

SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  pg_catalog.has_table_privilege(current_user, c.oid, 'INSERT') AS can_insert,
  pg_catalog.has_table_privilege(current_user, c.oid, 'UPDATE') AS can_update,
  pg_catalog.has_table_privilege(current_user, c.oid, 'DELETE') AS can_delete,
  pg_catalog.has_table_privilege(current_user, c.oid, 'TRUNCATE') AS can_truncate,
  pg_catalog.has_table_privilege(current_user, c.oid, 'TRIGGER') AS can_create_trigger
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind IN ('r', 'p')
ORDER BY n.nspname, c.relname;
