-- A no-row-read role cannot run pg_dump --schema-only on PostgreSQL 17:
-- pg_dump must ACCESS SHARE-lock each selected table, which requires SELECT.
-- Do not grant SELECT merely to pass this gate; it exposes table rows.
BEGIN TRANSACTION READ ONLY;

WITH export_role AS (
  SELECT oid, rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb,
         rolcanlogin, rolreplication, rolbypassrls, rolconnlimit, rolvaliduntil
  FROM pg_catalog.pg_roles
  WHERE rolname = current_user
),
user_schemas AS (
  SELECT oid, nspowner, nspname
  FROM pg_catalog.pg_namespace
  WHERE nspname !~ '^pg_' AND nspname <> 'information_schema'
),
user_relations AS (
  SELECT c.oid, c.relowner, c.relkind, n.nspname
  FROM pg_catalog.pg_class AS c
  JOIN user_schemas AS n ON n.oid = c.relnamespace
),
role_memberships AS (
  SELECT count(*) AS membership_count
  FROM pg_catalog.pg_auth_members AS membership
  JOIN export_role AS r
    ON membership.member = r.oid OR membership.roleid = r.oid
),
effective_access AS (
  SELECT
    pg_catalog.has_database_privilege(
      current_user, current_database(), 'CREATE'
    ) AS database_create,
    pg_catalog.pg_has_role(
      current_user,
      (SELECT datdba FROM pg_catalog.pg_database
       WHERE datname = current_database()),
      'USAGE'
    ) AS database_owner_privilege,
    EXISTS (
      SELECT 1 FROM user_schemas AS s
      WHERE pg_catalog.has_schema_privilege(current_user, s.oid, 'CREATE')
    ) AS schema_create,
    EXISTS (
      SELECT 1 FROM user_relations AS r
      WHERE r.relkind IN ('r', 'p', 'v', 'm', 'f')
        AND pg_catalog.has_table_privilege(
          current_user, r.oid, 'INSERT,UPDATE,DELETE,TRUNCATE,TRIGGER'
        )
    ) AS table_write,
    EXISTS (
      SELECT 1 FROM user_relations AS r
      WHERE r.relkind IN ('r', 'p', 'v', 'm', 'f')
        AND (
          pg_catalog.has_table_privilege(current_user, r.oid, 'SELECT')
          OR pg_catalog.has_any_column_privilege(current_user, r.oid, 'SELECT')
        )
    ) AS table_read,
    EXISTS (
      SELECT 1 FROM user_relations AS r
      WHERE r.relkind IN ('r', 'p', 'v', 'm', 'f')
        AND pg_catalog.has_table_privilege(current_user, r.oid, 'REFERENCES')
    ) AS table_references,
    EXISTS (
      SELECT 1 FROM user_relations AS r
      WHERE r.relkind = 'S'
        AND (
          pg_catalog.has_sequence_privilege(current_user, r.oid, 'USAGE')
          OR pg_catalog.has_sequence_privilege(current_user, r.oid, 'UPDATE')
        )
    ) AS sequence_access,
    EXISTS (
      SELECT 1
      FROM pg_catalog.pg_proc AS p
      JOIN user_schemas AS s ON s.oid = p.pronamespace
      WHERE p.prosecdef
        AND pg_catalog.has_schema_privilege(current_user, s.oid, 'USAGE')
        AND pg_catalog.has_function_privilege(current_user, p.oid, 'EXECUTE')
        AND NOT (
          s.nspname = 'public'
          AND p.proname = 'public_booking_catalog'
          AND p.proargtypes = '25'::oidvector
          AND p.proowner = 'booking_executor'::regrole
          AND pg_catalog.pg_get_function_result(p.oid) =
            'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text)'
          AND p.provolatile = 'v'
          AND p.proconfig @> ARRAY['search_path=pg_catalog']
          AND pg_catalog.md5(pg_catalog.replace(p.prosrc, E'\r', '')) =
            '827B0FABC10F9E507D112D05033F0E2F'
        )
    ) AS unexpected_definer_execute,
    EXISTS (
      SELECT 1 FROM user_schemas AS s
      WHERE s.nspowner = (SELECT oid FROM export_role)
    )
    OR EXISTS (
      SELECT 1 FROM user_relations AS r
      WHERE r.relowner = (SELECT oid FROM export_role)
    )
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS p
      JOIN user_schemas AS s ON s.oid = p.pronamespace
      WHERE p.proowner = (SELECT oid FROM export_role)
    )
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_type AS t
      JOIN user_schemas AS s ON s.oid = t.typnamespace
      WHERE t.typowner = (SELECT oid FROM export_role)
    ) AS owns_objects
)
SELECT CASE
  WHEN session_user <> current_user
    THEN 'BLOCKED|session_user_mismatch'
  WHEN current_database() <> 'postgres'
    THEN 'BLOCKED|wrong_database'
  WHEN current_setting('server_version_num')::integer / 10000 <> 17
    THEN 'BLOCKED|server_major'
  WHEN current_setting('transaction_read_only') <> 'on'
    OR current_setting('default_transaction_read_only') <> 'on'
    THEN 'BLOCKED|read_only_session_safeguard'
  WHEN NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_stat_ssl AS ssl
    WHERE ssl.pid = pg_catalog.pg_backend_pid() AND ssl.ssl
  ) THEN 'BLOCKED|tls'
  WHEN NOT EXISTS (
    SELECT 1 FROM export_role AS r
    WHERE r.rolname = 'booking_schema_export_ro'
      AND r.rolcanlogin AND NOT r.rolsuper AND NOT r.rolbypassrls
      AND NOT r.rolcreaterole AND NOT r.rolcreatedb
      AND NOT r.rolreplication AND NOT r.rolinherit
      AND r.rolconnlimit = 1
      AND r.rolvaliduntil > pg_catalog.clock_timestamp()
      AND r.rolvaliduntil <= pg_catalog.clock_timestamp() + interval '48 hours'
  ) THEN 'BLOCKED|role_attributes'
  WHEN (SELECT membership_count FROM role_memberships) <> 0
    THEN 'BLOCKED|role_membership'
  WHEN EXISTS (
    SELECT 1 FROM effective_access
    WHERE database_create OR database_owner_privilege OR schema_create
       OR table_write OR table_references OR table_read OR sequence_access
       OR unexpected_definer_execute OR owns_objects
  ) THEN 'BLOCKED|effective_or_indirect_privilege'
  ELSE 'BLOCKED|pg_dump_schema_only_requires_table_SELECT_for_ACCESS_SHARE_locks; this would expose rows and is not approved by the metadata-only role design'
END AS result;

ROLLBACK;
