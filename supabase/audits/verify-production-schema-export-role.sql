\set ON_ERROR_STOP on
BEGIN TRANSACTION READ ONLY;

WITH export_role AS (
  SELECT oid, rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb,
         rolcanlogin, rolreplication, rolbypassrls, rolconnlimit, rolvaliduntil
  FROM pg_catalog.pg_roles
  WHERE rolname = 'booking_schema_export_ro'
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
object_ownership AS (
  SELECT
    EXISTS (
      SELECT 1 FROM user_schemas
      WHERE nspowner = (SELECT oid FROM export_role)
    )
    OR EXISTS (
      SELECT 1 FROM user_relations
      WHERE relowner = (SELECT oid FROM export_role)
    )
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS p
      JOIN user_schemas AS n ON n.oid = p.pronamespace
      WHERE p.proowner = (SELECT oid FROM export_role)
    )
    OR EXISTS (
      SELECT 1 FROM pg_catalog.pg_type AS t
      JOIN user_schemas AS n ON n.oid = t.typnamespace
      WHERE t.typowner = (SELECT oid FROM export_role)
    ) AS owns_objects
),
effective_access AS (
  SELECT
    pg_catalog.has_database_privilege(
      'booking_schema_export_ro', current_database(), 'CREATE'
    ) AS database_create,
    pg_catalog.has_database_privilege(
      'booking_schema_export_ro', current_database(), 'TEMP'
    ) AS database_temp,
    pg_catalog.pg_has_role(
      (SELECT oid FROM export_role),
      (SELECT datdba FROM pg_catalog.pg_database
       WHERE datname = current_database()),
      'USAGE'
    ) AS database_owner_privilege,
    EXISTS (
      SELECT 1
      FROM user_schemas AS n
      WHERE pg_catalog.has_schema_privilege(
        'booking_schema_export_ro', n.oid, 'CREATE'
      )
    ) AS schema_create,
    EXISTS (
      SELECT 1 FROM user_relations AS c
      WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f')
        AND pg_catalog.has_table_privilege(
          'booking_schema_export_ro', c.oid,
          'INSERT,UPDATE,DELETE,TRUNCATE,TRIGGER'
        )
    ) AS table_write,
    EXISTS (
      SELECT 1 FROM user_relations AS c
      WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f')
        AND pg_catalog.has_table_privilege(
          'booking_schema_export_ro', c.oid, 'REFERENCES'
        )
    ) AS table_references,
    EXISTS (
      SELECT 1 FROM user_relations AS c
      WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f')
        AND (
          pg_catalog.has_table_privilege(
            'booking_schema_export_ro', c.oid, 'SELECT'
          )
          OR pg_catalog.has_any_column_privilege(
            'booking_schema_export_ro', c.oid, 'SELECT'
          )
        )
    ) AS table_read,
    EXISTS (
      SELECT 1 FROM user_relations AS c
      WHERE c.relkind = 'S'
        AND (
          pg_catalog.has_sequence_privilege(
            'booking_schema_export_ro'::name, c.oid, 'USAGE'
          )
          OR pg_catalog.has_sequence_privilege(
            'booking_schema_export_ro'::name, c.oid, 'UPDATE'
          )
        )
    ) AS sequence_write,
    EXISTS (
      SELECT 1
      FROM pg_catalog.pg_proc AS p
      JOIN user_schemas AS n ON n.oid = p.pronamespace
        AND p.prosecdef
        AND pg_catalog.has_schema_privilege(
          'booking_schema_export_ro', n.oid, 'USAGE'
        )
        AND pg_catalog.has_function_privilege(
          'booking_schema_export_ro', p.oid, 'EXECUTE'
        )
        AND NOT (
          n.nspname = 'public'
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
    ) AS unexpected_definer_execute
),
role_settings AS (
  SELECT
    EXISTS (
      SELECT 1
      FROM pg_catalog.pg_db_role_setting AS setting
      JOIN pg_catalog.pg_roles AS r ON r.oid = setting.setrole
      WHERE r.rolname = 'booking_schema_export_ro'
        AND setting.setdatabase = 0
        AND EXISTS (
          SELECT 1 FROM unnest(setting.setconfig) AS config
          WHERE config LIKE 'default_transaction_read_only=on'
        )
    ) AS default_read_only_setting
)
SELECT CASE
  WHEN NOT EXISTS (SELECT 1 FROM export_role) THEN 'BLOCKED|role_missing'
  WHEN EXISTS (
    SELECT 1 FROM export_role
    WHERE rolsuper OR NOT rolcanlogin OR rolcreaterole OR rolcreatedb
       OR rolreplication OR rolbypassrls OR rolinherit OR rolconnlimit <> 1
       OR rolvaliduntil IS NULL OR rolvaliduntil <= pg_catalog.clock_timestamp()
       OR rolvaliduntil > pg_catalog.clock_timestamp() + interval '48 hours'
  ) THEN 'BLOCKED|role_attributes'
  WHEN (SELECT membership_count FROM role_memberships) <> 0
    THEN 'BLOCKED|role_membership'
  WHEN (SELECT owns_objects FROM object_ownership)
    THEN 'BLOCKED|object_ownership'
  WHEN EXISTS (
    SELECT 1 FROM effective_access
    WHERE database_create OR database_owner_privilege OR schema_create
       OR table_write OR table_references OR table_read OR sequence_write
       OR unexpected_definer_execute
  ) THEN 'BLOCKED|effective_privileges'
  WHEN NOT (SELECT default_read_only_setting FROM role_settings)
    THEN 'BLOCKED|read_only_default_missing'
  ELSE 'PASS|role attributes, expiry, membership, ownership, effective writes, and reviewed SECURITY DEFINER access; inherited TEMP='
       || (SELECT database_temp::text FROM effective_access)
       || '; default_transaction_read_only is a session safeguard, not an authorization boundary'
END AS result;
ROLLBACK;
