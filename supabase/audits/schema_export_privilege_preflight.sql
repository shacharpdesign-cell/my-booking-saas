-- Metadata-only preflight for an independently verified export target.
-- Inspect all results and the role's complete effective privileges before export.
-- This does not prove that SECURITY DEFINER routines or external access are safe.
BEGIN TRANSACTION READ ONLY;

SELECT current_database() AS database_name,
       session_user AS authenticated_role,
       current_user AS executing_role,
       current_setting('server_version') AS server_version,
       current_setting('default_transaction_read_only') AS default_read_only,
       current_setting('transaction_read_only') AS transaction_read_only;

SELECT ssl, version AS tls_version
FROM pg_catalog.pg_stat_ssl
WHERE pid = pg_catalog.pg_backend_pid();

SELECT r.rolname, r.rolcanlogin, r.rolsuper, r.rolbypassrls,
       r.rolcreatedb, r.rolcreaterole, r.rolreplication,
       pg_catalog.pg_has_role(r.oid, 'USAGE') AS privileges_inherited,
       pg_catalog.pg_has_role(r.oid, 'SET') AS can_set_role
FROM pg_catalog.pg_roles AS r
WHERE r.rolname = current_user
   OR pg_catalog.pg_has_role(r.oid, 'USAGE')
   OR pg_catalog.pg_has_role(r.oid, 'SET')
ORDER BY r.rolname;

SELECT n.nspname AS schema_name,
       pg_catalog.pg_has_role(n.nspowner, 'USAGE') AS owner_privileges,
       pg_catalog.pg_has_role(n.nspowner, 'SET') AS can_assume_owner,
       pg_catalog.has_schema_privilege(n.oid, 'USAGE') AS has_usage,
       pg_catalog.has_schema_privilege(n.oid, 'CREATE') AS has_create
FROM pg_catalog.pg_namespace AS n
WHERE n.nspname IN ('public', 'phase2_private')
ORDER BY n.nspname;

SELECT n.nspname AS schema_name, c.relname, c.relkind,
       pg_catalog.pg_has_role(c.relowner, 'USAGE') AS owner_privileges,
       pg_catalog.pg_has_role(c.relowner, 'SET') AS can_assume_owner,
       pg_catalog.has_table_privilege(c.oid, 'SELECT') AS table_select,
       pg_catalog.has_table_privilege(c.oid, 'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
         AS table_write_or_control,
       pg_catalog.has_any_column_privilege(c.oid, 'INSERT,UPDATE,REFERENCES')
         AS column_write_or_references
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private')
  AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
ORDER BY n.nspname, c.relname;

SELECT n.nspname AS schema_name, c.relname,
       pg_catalog.pg_has_role(c.relowner, 'USAGE') AS owner_privileges,
       pg_catalog.pg_has_role(c.relowner, 'SET') AS can_assume_owner,
       pg_catalog.has_sequence_privilege(c.oid, 'USAGE,UPDATE') AS can_change_sequence
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private') AND c.relkind = 'S'
ORDER BY n.nspname, c.relname;

SELECT n.nspname AS schema_name, p.proname,
       pg_catalog.pg_get_function_identity_arguments(p.oid) AS arguments,
       pg_catalog.pg_has_role(p.proowner, 'USAGE') AS owner_privileges,
       pg_catalog.pg_has_role(p.proowner, 'SET') AS can_assume_owner,
       p.prosecdef AS security_definer,
       pg_catalog.has_function_privilege(p.oid, 'EXECUTE') AS can_execute
FROM pg_catalog.pg_proc AS p
JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
WHERE n.nspname IN ('public', 'phase2_private')
  AND (pg_catalog.pg_has_role(p.proowner, 'USAGE')
       OR pg_catalog.pg_has_role(p.proowner, 'SET')
       OR (p.prosecdef AND pg_catalog.has_function_privilege(p.oid, 'EXECUTE')))
ORDER BY n.nspname, p.proname, arguments;

SELECT pg_catalog.pg_has_role(d.datdba, 'USAGE') AS owner_privileges,
       pg_catalog.pg_has_role(d.datdba, 'SET') AS can_assume_owner,
       pg_catalog.has_database_privilege(d.oid, 'CREATE') AS database_create,
       pg_catalog.has_database_privilege(d.oid, 'TEMPORARY') AS database_temporary
FROM pg_catalog.pg_database AS d
WHERE d.datname = current_database();

ROLLBACK;
