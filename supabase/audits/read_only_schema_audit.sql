-- Read-only schema and migration-baseline evidence.
-- This script reads PostgreSQL catalog metadata only. It never reads application
-- rows. Its only non-catalog data query reads migration-version metadata and only
-- when the expected history relation and version column exist. Feature statuses
-- below are schema fingerprints, not proof that a migration was recorded/applied.
-- Run with psql against an explicitly approved target using a read-only role.
-- Local example:
--   psql -X -v ON_ERROR_STOP=1 -f supabase/audits/read_only_schema_audit.sql
\set ON_ERROR_STOP on

BEGIN TRANSACTION READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '60s';

SELECT
  'target' AS section,
  current_database() AS database_name,
  current_user AS executing_role,
  session_user AS authenticated_session_role,
  current_setting('application_name') AS application_name,
  current_setting('server_version') AS server_version,
  current_setting('transaction_read_only') AS transaction_read_only;

-- Inspect migration-history structure without reading version values yet.
SELECT
  'migration_history_catalog' AS section,
  n.nspname AS schema_name,
  c.relname AS relation_name,
  c.relkind AS relation_kind,
  a.attname AS column_name,
  pg_catalog.format_type(a.atttypid, a.atttypmod) AS data_type,
  CASE
    WHEN c.oid IS NULL THEN 'ABSENT'
    WHEN a.attname = 'version' THEN 'VERSION_COLUMN_PRESENT'
    ELSE 'RELATION_PRESENT'
  END AS evidence
FROM (VALUES ('supabase_migrations'::name, 'schema_migrations'::name)) AS expected(schema_name, relation_name)
LEFT JOIN pg_catalog.pg_namespace AS n
  ON n.nspname = expected.schema_name
LEFT JOIN pg_catalog.pg_class AS c
  ON c.relnamespace = n.oid
 AND c.relname = expected.relation_name
LEFT JOIN pg_catalog.pg_attribute AS a
  ON a.attrelid = c.oid
 AND a.attnum > 0
 AND NOT a.attisdropped
ORDER BY a.attnum;

-- psql conditional prevents an undefined-table error on projects without history.
-- Read only version identifiers; do not select names, statements, or other rows.
SELECT EXISTS (
  SELECT 1
  FROM pg_catalog.pg_namespace AS n
  JOIN pg_catalog.pg_class AS c ON c.relnamespace = n.oid
  JOIN pg_catalog.pg_attribute AS a ON a.attrelid = c.oid
  WHERE n.nspname = 'supabase_migrations'
    AND c.relname = 'schema_migrations'
    AND c.relkind IN ('r', 'p')
    AND NOT c.relrowsecurity
    AND a.attname = 'version'
    AND a.attnum > 0
    AND NOT a.attisdropped
    AND pg_catalog.has_schema_privilege(current_user, n.oid, 'USAGE')
    AND pg_catalog.has_column_privilege(current_user, c.oid, a.attnum, 'SELECT')
) AS audit_history_has_version_column \gset
\if :audit_history_has_version_column
SELECT
  'migration_history_access' AS section,
  'READABLE' AS evidence;
SELECT
  'migration_history_versions' AS section,
  version::text AS migration_version
FROM supabase_migrations.schema_migrations
ORDER BY version::text;
\else
SELECT
  'migration_history_access' AS section,
  CASE
    WHEN NOT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_namespace AS n
      JOIN pg_catalog.pg_class AS c ON c.relnamespace = n.oid
      WHERE n.nspname = 'supabase_migrations'
        AND c.relname = 'schema_migrations'
        AND c.relkind IN ('r', 'p')
    ) THEN 'UNAVAILABLE: history relation absent'
    WHEN NOT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_namespace AS n
      JOIN pg_catalog.pg_class AS c ON c.relnamespace = n.oid
      JOIN pg_catalog.pg_attribute AS a ON a.attrelid = c.oid
      WHERE n.nspname = 'supabase_migrations'
        AND c.relname = 'schema_migrations'
        AND a.attname = 'version'
        AND a.attnum > 0
        AND NOT a.attisdropped
    ) THEN 'UNAVAILABLE: version column absent'
    WHEN EXISTS (
      SELECT 1
      FROM pg_catalog.pg_namespace AS n
      JOIN pg_catalog.pg_class AS c ON c.relnamespace = n.oid
      WHERE n.nspname = 'supabase_migrations'
        AND c.relname = 'schema_migrations'
        AND c.relkind IN ('r', 'p')
        AND c.relrowsecurity
    ) THEN 'UNAVAILABLE: history table RLS may hide versions'
    WHEN NOT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_namespace AS n
      JOIN pg_catalog.pg_class AS c ON c.relnamespace = n.oid
      WHERE n.nspname = 'supabase_migrations'
        AND c.relname = 'schema_migrations'
        AND pg_catalog.has_schema_privilege(current_user, n.oid, 'USAGE')
    ) THEN 'UNAVAILABLE: schema USAGE privilege required'
    ELSE 'UNAVAILABLE: SELECT on version column required'
  END AS evidence;
SELECT
  'migration_history_versions' AS section,
  'UNAVAILABLE: see migration_history_access' AS evidence;
\endif

-- Relation names, kinds, and row-security flags only; no relation rows are read.
SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  CASE c.relkind
    WHEN 'r' THEN 'table'
    WHEN 'p' THEN 'partitioned_table'
    WHEN 'v' THEN 'view'
    WHEN 'm' THEN 'materialized_view'
    WHEN 'f' THEN 'foreign_table'
    ELSE c.relkind::text
  END AS relation_kind,
  c.relrowsecurity AS row_level_security_enabled,
  c.relforcerowsecurity AS row_level_security_forced
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
ORDER BY n.nspname, c.relname;

-- Column definitions only; no values or table defaults are evaluated.
SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  a.attnum AS ordinal_position,
  a.attname AS column_name,
  pg_catalog.format_type(a.atttypid, a.atttypmod) AS data_type,
  NOT a.attnotnull AS is_nullable,
  a.attidentity AS identity_kind,
  a.attgenerated AS generated_kind
FROM pg_catalog.pg_attribute AS a
JOIN pg_catalog.pg_class AS c ON c.oid = a.attrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
  AND a.attnum > 0
  AND NOT a.attisdropped
ORDER BY n.nspname, c.relname, a.attnum;

SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  con.conname AS constraint_name,
  con.contype AS constraint_kind,
  con.convalidated AS is_validated,
  pg_catalog.pg_get_constraintdef(con.oid, true) AS definition
FROM pg_catalog.pg_constraint AS con
JOIN pg_catalog.pg_class AS c ON c.oid = con.conrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
ORDER BY n.nspname, c.relname, con.conname;

SELECT
  table_ns.nspname AS schema_name,
  table_class.relname AS table_name,
  index_class.relname AS index_name,
  idx.indisprimary AS is_primary,
  idx.indisunique AS is_unique,
  idx.indisvalid AS is_valid,
  pg_catalog.pg_get_indexdef(index_class.oid) AS definition
FROM pg_catalog.pg_index AS idx
JOIN pg_catalog.pg_class AS table_class ON table_class.oid = idx.indrelid
JOIN pg_catalog.pg_namespace AS table_ns ON table_ns.oid = table_class.relnamespace
JOIN pg_catalog.pg_class AS index_class ON index_class.oid = idx.indexrelid
WHERE table_ns.nspname IN ('public', 'phase2_private', 'supabase_migrations')
ORDER BY table_ns.nspname, table_class.relname, index_class.relname;

SELECT
  n.nspname AS schema_name,
  c.relname AS table_name,
  p.polname AS policy_name,
  p.polcmd AS command,
  p.polpermissive AS is_permissive,
  COALESCE((
    SELECT string_agg(
      CASE WHEN role_oid = 0 THEN 'PUBLIC' ELSE role_info.rolname END,
      ', ' ORDER BY CASE WHEN role_oid = 0 THEN 'PUBLIC' ELSE role_info.rolname END
    )
    FROM unnest(p.polroles) AS role_oid
    LEFT JOIN pg_catalog.pg_roles AS role_info ON role_info.oid = role_oid
  ), '') AS roles,
  pg_catalog.pg_get_expr(p.polqual, p.polrelid) AS using_expression,
  pg_catalog.pg_get_expr(p.polwithcheck, p.polrelid) AS check_expression
FROM pg_catalog.pg_policy AS p
JOIN pg_catalog.pg_class AS c ON c.oid = p.polrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
ORDER BY n.nspname, c.relname, p.polname;

SELECT
  n.nspname AS schema_name,
  c.relname AS table_name,
  t.tgname AS trigger_name,
  t.tgenabled AS enabled_state,
  pg_catalog.pg_get_triggerdef(t.oid, true) AS definition,
  trigger_function.proname AS function_name
FROM pg_catalog.pg_trigger AS t
JOIN pg_catalog.pg_class AS c ON c.oid = t.tgrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_proc AS trigger_function ON trigger_function.oid = t.tgfoid
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND NOT t.tgisinternal
ORDER BY n.nspname, c.relname, t.tgname;

SELECT
  n.nspname AS schema_name,
  p.proname AS function_name,
  pg_catalog.pg_get_function_identity_arguments(p.oid) AS identity_arguments,
  pg_catalog.pg_get_function_result(p.oid) AS result_type,
  language_info.lanname AS language,
  p.prokind AS function_kind,
  p.prosecdef AS security_definer,
  owner_info.rolname AS owner,
  ARRAY(
    SELECT pg_catalog.split_part(setting, '=', 1)
    FROM unnest(p.proconfig) AS setting
  ) AS configured_setting_names
FROM pg_catalog.pg_proc AS p
JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
JOIN pg_catalog.pg_language AS language_info ON language_info.oid = p.prolang
JOIN pg_catalog.pg_roles AS owner_info ON owner_info.oid = p.proowner
WHERE n.nspname IN ('public', 'phase2_private', 'auth')
ORDER BY n.nspname, p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid);

-- Explicit relation grants, including defaults resolved from catalog ACL rules.
SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  grantor_info.rolname AS grantor,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(
  COALESCE(c.relacl, pg_catalog.acldefault('r', c.relowner))
) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor_info ON grantor_info.oid = acl.grantor
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
ORDER BY n.nspname, c.relname, grantee, acl.privilege_type;

SELECT
  n.nspname AS schema_name,
  c.relname AS sequence_name,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  grantor_info.rolname AS grantor,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(
  COALESCE(c.relacl, pg_catalog.acldefault('S', c.relowner))
) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor_info ON grantor_info.oid = acl.grantor
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind = 'S'
ORDER BY n.nspname, c.relname, grantee, acl.privilege_type;

SELECT
  n.nspname AS schema_name,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  grantor_info.rolname AS grantor,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_namespace AS n
CROSS JOIN LATERAL pg_catalog.aclexplode(
  COALESCE(n.nspacl, pg_catalog.acldefault('n', n.nspowner))
) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor_info ON grantor_info.oid = acl.grantor
WHERE n.nspname IN ('public', 'phase2_private', 'auth', 'supabase_migrations')
ORDER BY n.nspname, grantee, acl.privilege_type;

SELECT
  d.datname AS database_name,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  grantor_info.rolname AS grantor,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_database AS d
CROSS JOIN LATERAL pg_catalog.aclexplode(
  COALESCE(d.datacl, pg_catalog.acldefault('d', d.datdba))
) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor_info ON grantor_info.oid = acl.grantor
WHERE d.datname = current_database()
ORDER BY d.datname, grantee, acl.privilege_type;

SELECT
  n.nspname AS schema_name,
  owner_info.rolname AS grantor,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  d.defaclobjtype AS object_type,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_default_acl AS d
JOIN pg_catalog.pg_namespace AS n ON n.oid = d.defaclnamespace
JOIN pg_catalog.pg_roles AS owner_info ON owner_info.oid = d.defaclrole
CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
WHERE n.nspname IN ('public', 'phase2_private', 'auth', 'supabase_migrations')
ORDER BY n.nspname, owner_info.rolname, grantee, d.defaclobjtype, acl.privilege_type;

SELECT
  current_database() AS database_name,
  pg_catalog.has_database_privilege(current_user, current_database(), 'CREATE') AS can_create_schemas,
  pg_catalog.has_database_privilege(current_user, current_database(), 'TEMP') AS can_create_temp_objects,
  n.nspname AS schema_name,
  pg_catalog.has_schema_privilege(current_user, n.oid, 'CREATE') AS can_create_objects_in_schema
FROM pg_catalog.pg_namespace AS n
WHERE n.nspname IN ('public', 'phase2_private', 'auth', 'supabase_migrations', 'extensions')
ORDER BY n.nspname;

-- Explicit column-level grants only; absent ACLs mean no column-specific grant.
SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  a.attname AS column_name,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  grantor_info.rolname AS grantor,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_attribute AS a
JOIN pg_catalog.pg_class AS c ON c.oid = a.attrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(a.attacl) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor_info ON grantor_info.oid = acl.grantor
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind IN ('r', 'p')
  AND a.attnum > 0
  AND NOT a.attisdropped
  AND a.attacl IS NOT NULL
ORDER BY n.nspname, c.relname, a.attname, grantee, acl.privilege_type;

-- Effective write capabilities for this login on audited catalog targets.
SELECT
  n.nspname AS schema_name,
  c.relname AS relation_name,
  pg_catalog.has_table_privilege(current_user, c.oid, 'INSERT')
    OR pg_catalog.has_any_column_privilege(current_user, c.oid, 'INSERT') AS can_insert,
  pg_catalog.has_table_privilege(current_user, c.oid, 'UPDATE')
    OR pg_catalog.has_any_column_privilege(current_user, c.oid, 'UPDATE') AS can_update,
  pg_catalog.has_table_privilege(current_user, c.oid, 'DELETE') AS can_delete,
  pg_catalog.has_table_privilege(current_user, c.oid, 'TRUNCATE') AS can_truncate,
  pg_catalog.has_table_privilege(current_user, c.oid, 'TRIGGER') AS can_create_trigger
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public', 'phase2_private', 'supabase_migrations')
  AND c.relkind IN ('r', 'p')
ORDER BY n.nspname, c.relname;

SELECT
  n.nspname AS schema_name,
  p.proname AS function_name,
  pg_catalog.pg_get_function_identity_arguments(p.oid) AS identity_arguments,
  CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee_info.rolname END AS grantee,
  grantor_info.rolname AS grantor,
  acl.privilege_type,
  acl.is_grantable
FROM pg_catalog.pg_proc AS p
JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(
  COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee_info ON grantee_info.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor_info ON grantor_info.oid = acl.grantor
WHERE n.nspname IN ('public', 'phase2_private', 'auth')
ORDER BY n.nspname, p.proname, identity_arguments, grantee, acl.privilege_type;

SELECT
  rolname AS role_name,
  rolsuper AS is_superuser,
  rolinherit AS inherits_privileges,
  rolcreaterole AS can_create_roles,
  rolcreatedb AS can_create_databases,
  rolcanlogin AS can_login,
  rolreplication AS can_replicate,
  rolbypassrls AS bypasses_row_security,
  rolconnlimit AS connection_limit
FROM pg_catalog.pg_roles
WHERE rolname IN (
  'anon', 'authenticated', 'service_role', 'postgres', 'supabase_admin',
  'booking_api', 'booking_executor', 'cli_login_postgres'
) OR rolname = current_user
ORDER BY rolname;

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
   OR member.rolname IN (
     'anon', 'authenticated', 'service_role', 'postgres', 'supabase_admin',
     'booking_api', 'booking_executor', 'cli_login_postgres'
   )
   OR member.rolname = current_user
ORDER BY granted.rolname, member.rolname;

SELECT
  e.extname AS extension_name,
  n.nspname AS installed_schema,
  e.extversion AS extension_version
FROM pg_catalog.pg_extension AS e
JOIN pg_catalog.pg_namespace AS n ON n.oid = e.extnamespace
WHERE e.extname IN ('btree_gist', 'pgcrypto', 'uuid-ossp')
ORDER BY e.extname;

-- A complete fingerprint means all listed schema markers are present;
-- zero markers means none were observed; partial evidence remains Unknown.
-- Marker presence does not verify each object's full definition or migration history.
WITH expected(feature, marker_kind, schema_name, object_name, parent_name) AS (
  VALUES
    ('Phase 2A foundation', 'rls_enabled', 'public', 'profiles', NULL),
    ('Phase 2A foundation', 'rls_enabled', 'public', 'services', NULL),
    ('Phase 2A foundation', 'rls_enabled', 'public', 'appointments', NULL),
    ('Phase 2A foundation', 'column', 'public', 'weekly_hours', 'profiles'),
    ('Phase 2A foundation', 'column', 'public', 'slot_interval_minutes', 'profiles'),
    ('Phase 2A foundation', 'column', 'public', 'is_active', 'services'),
    ('Phase 2A foundation', 'column', 'public', 'duration_minutes_snapshot', 'appointments'),
    ('Phase 2A foundation', 'constraint', 'public', 'profiles_slot_interval_minutes_check', 'profiles'),
    ('Phase 2A foundation', 'constraint', 'public', 'profiles_weekly_hours_check', 'profiles'),
    ('Phase 2A foundation', 'constraint', 'public', 'profiles_auth_user_fkey', 'profiles'),
    ('Phase 2A foundation', 'constraint', 'public', 'services_duration_minutes_positive', 'services'),
    ('Phase 2A foundation', 'constraint', 'public', 'appointments_status_check', 'appointments'),
    ('Phase 2A foundation', 'constraint', 'public', 'appointments_finite_times_check', 'appointments'),
    ('Phase 2A foundation', 'constraint', 'public', 'appointments_positive_interval_check', 'appointments'),
    ('Phase 2A foundation', 'constraint', 'public', 'appointments_duration_snapshot_positive', 'appointments'),
    ('Phase 2A foundation', 'constraint', 'public', 'appointments_no_overlap', 'appointments'),
    ('Phase 2A foundation', 'constraint', 'public', 'appointments_duration_integrity_check', 'appointments'),
    ('Phase 2A foundation', 'index', 'public', 'appointments_profile_start_idx', 'appointments'),
    ('Phase 2A foundation', 'index', 'public', 'appointments_profile_service_idx', 'appointments'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_profiles_owner_select', 'profiles'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_profiles_owner_insert', 'profiles'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_profiles_owner_update', 'profiles'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_services_owner_select', 'services'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_services_owner_insert', 'services'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_services_owner_update', 'services'),
    ('Phase 2A foundation', 'policy', 'public', 'phase2a_appointments_owner_select', 'appointments'),
    ('Phase 2A foundation', 'extension', NULL, 'btree_gist', NULL),
    ('Phase 2A foundation', 'function', 'public', 'phase2a_weekly_hours_valid', NULL),
    ('Phase 2A foundation', 'trigger', 'public', 'phase2a_appointment_write_barrier', 'appointments'),
    ('Phase 2B booking', 'role', NULL, 'booking_api', NULL),
    ('Phase 2B booking', 'role', NULL, 'booking_executor', NULL),
    ('Phase 2B booking', 'rls_enabled', 'public', 'profiles', NULL),
    ('Phase 2B booking', 'rls_enabled', 'public', 'services', NULL),
    ('Phase 2B booking', 'rls_enabled', 'public', 'appointments', NULL),
    ('Phase 2B booking', 'rls_enabled', 'public', 'customers', NULL),
    ('Phase 2B booking', 'rls_enabled', 'phase2_private', 'pilot_control', NULL),
    ('Phase 2B booking', 'rls_enabled', 'phase2_private', 'booking_rate_limits', NULL),
    ('Phase 2B booking', 'rls_enabled', 'phase2_private', 'appointment_cancellation_tokens', NULL),
    ('Phase 2B booking', 'table', 'public', 'customers', NULL),
    ('Phase 2B booking', 'table', 'phase2_private', 'pilot_control', NULL),
    ('Phase 2B booking', 'table', 'phase2_private', 'booking_rate_limits', NULL),
    ('Phase 2B booking', 'table', 'phase2_private', 'appointment_cancellation_tokens', NULL),
    ('Phase 2B booking', 'column', 'public', 'customer_id', 'appointments'),
    ('Phase 2B booking', 'column', 'public', 'price_snapshot', 'appointments'),
    ('Phase 2B booking', 'column', 'public', 'cancelled_at', 'appointments'),
    ('Phase 2B booking', 'column', 'public', 'cancelled_by', 'appointments'),
    ('Phase 2B booking', 'column', 'public', 'cancellation_reason', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'appointments_profile_customer_fkey', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'appointments_price_snapshot_nonnegative', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'appointments_cancellation_actor_check', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'appointments_cancellation_reason_length_check', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'appointments_cancellation_metadata_check', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'appointments_cancellation_reason_scope_check', 'appointments'),
    ('Phase 2B booking', 'constraint', 'public', 'services_price_finite_nonnegative', 'services'),
    ('Phase 2B booking', 'index', 'public', 'appointments_profile_customer_idx', 'appointments'),
    ('Phase 2B booking', 'index', 'phase2_private', 'booking_rate_limits_window_idx', 'booking_rate_limits'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_profiles_executor_select', 'profiles'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_services_executor_select', 'services'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_appointments_executor_select', 'appointments'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_appointments_executor_insert', 'appointments'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_appointments_executor_update', 'appointments'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_customers_owner_select', 'customers'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_customers_executor_select', 'customers'),
    ('Phase 2B booking', 'policy', 'public', 'phase2b_customers_executor_insert', 'customers'),
    ('Phase 2B booking', 'trigger', 'public', 'phase2b_pilot_write_gate_appointments', 'appointments'),
    ('Phase 2B booking', 'trigger', 'public', 'phase2b_pilot_write_gate_profiles', 'profiles'),
    ('Phase 2B booking', 'trigger', 'public', 'phase2b_pilot_write_gate_services', 'services'),
    ('Phase 2B booking', 'trigger', 'public', 'phase2b_pilot_write_gate_customers', 'customers'),
    ('Phase 2B booking', 'function', 'public', 'consume_booking_rate_limit', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'pilot_writes_enabled', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'guard_pilot_writes', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'lock_profile_by_id', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'lock_profile_by_slug', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'lock_service_rows', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'lock_customer', NULL),
    ('Phase 2B booking', 'function', 'public', 'booking_create', NULL),
    ('Phase 2B booking', 'function', 'public', 'owner_create_appointment', NULL),
    ('Phase 2B booking', 'function', 'public', 'owner_transition_appointment', NULL),
    ('Phase 2B booking', 'function', 'public', 'owner_reschedule_appointment', NULL),
    ('Phase 2B booking', 'function', 'public', 'customer_appointment_management', NULL),
    ('Phase 2B booking', 'function', 'public', 'customer_cancel_appointment', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'create_appointment', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'validate_slot', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'resolve_jerusalem_label', NULL),
    ('Phase 2B booking', 'function', 'phase2_private', 'resolve_opening_window', NULL),
    ('Barber booking', 'table', 'public', 'profiles', NULL),
    ('Barber booking', 'table', 'public', 'services', NULL),
    ('Barber booking', 'table', 'public', 'appointments', NULL),
    ('Barber booking', 'rls_enabled', 'public', 'profiles', NULL),
    ('Barber booking', 'rls_enabled', 'public', 'services', NULL),
    ('Barber booking', 'rls_enabled', 'public', 'appointments', NULL),
    ('Barber booking', 'column', 'public', 'duration_minutes_snapshot', 'appointments'),
    ('Barber booking', 'function', 'public', 'public_booking_catalog', NULL),
    ('Barber booking', 'function', 'public', 'public_available_slots', NULL),
    ('Barber booking', 'function', 'public', 'booking_create', NULL),
    ('Barber booking', 'function', 'public', 'owner_create_appointment', NULL),
    ('Customer information', 'column', 'public', 'city', 'profiles'),
    ('Customer information', 'column', 'public', 'customer_information', 'profiles'),
    ('Customer information', 'constraint', 'public', 'profiles_address_length', 'profiles'),
    ('Customer information', 'constraint', 'public', 'profiles_city_length', 'profiles'),
    ('Customer information', 'constraint', 'public', 'profiles_customer_information_length', 'profiles'),
    ('Customer information', 'function_output', 'public', 'customer_information', 'public_booking_catalog'),
    ('Public booking policy', 'column', 'public', 'cancellation_notice_hours', 'profiles'),
    ('Public booking policy', 'constraint', 'public', 'profiles_cancellation_notice_hours_check', 'profiles'),
    ('Public booking policy', 'function_output', 'public', 'cancellation_notice_hours', 'public_booking_catalog'),
    ('Public booking policy', 'function', 'public', 'public_booking_catalog', NULL),
    ('Business Type', 'column', 'public', 'business_type', 'profiles'),
    ('Business Type', 'constraint', 'public', 'profiles_business_type_check', 'profiles'),
    ('Business Type', 'function', 'public', 'public_business_type', NULL),
    ('Business Type', 'trigger', 'public', 'appointments_business_type_booking_guard', 'appointments'),
    ('Admin', 'column', 'public', 'business_status', 'profiles'),
    ('Admin', 'constraint', 'public', 'profiles_business_status_check', 'profiles'),
    ('Admin', 'table', 'phase2_private', 'platform_admins', NULL),
    ('Admin', 'table', 'phase2_private', 'platform_admin_audit_log', NULL),
    ('Admin', 'index', 'phase2_private', 'platform_admin_audit_log_created_idx', 'platform_admin_audit_log'),
    ('Admin', 'rls_enabled', 'phase2_private', 'platform_admins', NULL),
    ('Admin', 'rls_enabled', 'phase2_private', 'platform_admin_audit_log', NULL),
    ('Admin', 'function', 'public', 'platform_admin_check', NULL),
    ('Admin', 'function', 'public', 'platform_admin_list_businesses', NULL),
    ('Admin', 'function', 'public', 'platform_admin_create_business', NULL),
    ('Admin', 'function', 'public', 'platform_admin_set_business_status', NULL),
    ('Admin', 'function', 'public', 'public_business_is_active', NULL),
    ('Admin', 'function', 'phase2_private', 'is_platform_admin', NULL),
    ('Admin', 'function', 'phase2_private', 'guard_business_status_booking_write', NULL),
    ('Admin', 'policy', 'phase2_private', 'phase2c_platform_admins_executor_select', 'platform_admins'),
    ('Admin', 'policy', 'phase2_private', 'phase2c_platform_admin_audit_executor_select', 'platform_admin_audit_log'),
    ('Admin', 'policy', 'phase2_private', 'phase2c_platform_admin_audit_executor_insert', 'platform_admin_audit_log'),
    ('Admin', 'policy', 'public', 'phase2c_profiles_admin_executor_insert', 'profiles'),
    ('Admin', 'policy', 'public', 'phase2c_profiles_admin_executor_update', 'profiles'),
    ('Admin', 'trigger', 'public', 'appointments_business_status_booking_guard', 'appointments'),
    ('Trainer MVP', 'table', 'public', 'trainer_series', NULL),
    ('Trainer MVP', 'table', 'public', 'trainer_sessions', NULL),
    ('Trainer MVP', 'table', 'public', 'trainer_registrations', NULL),
    ('Trainer MVP', 'table', 'phase2_private', 'trainer_registration_tokens', NULL),
    ('Trainer MVP', 'rls_enabled', 'public', 'trainer_series', NULL),
    ('Trainer MVP', 'rls_enabled', 'public', 'trainer_sessions', NULL),
    ('Trainer MVP', 'rls_enabled', 'public', 'trainer_registrations', NULL),
    ('Trainer MVP', 'rls_enabled', 'phase2_private', 'trainer_registration_tokens', NULL),
    ('Trainer MVP', 'constraint', 'public', 'trainer_series_date_range_check', 'trainer_series'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_series_profile_id_id_key', 'trainer_series'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_series_profile_fkey', 'trainer_series'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_series_service_fkey', 'trainer_series'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_sessions_end_after_start', 'trainer_sessions'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_sessions_profile_id_id_key', 'trainer_sessions'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_sessions_profile_fkey', 'trainer_sessions'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_sessions_service_fkey', 'trainer_sessions'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_sessions_series_fkey', 'trainer_sessions'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_registrations_profile_session_customer_key', 'trainer_registrations'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_registrations_profile_session_fkey', 'trainer_registrations'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_registrations_profile_customer_fkey', 'trainer_registrations'),
    ('Trainer MVP', 'constraint', 'public', 'trainer_registrations_cancel_state_check', 'trainer_registrations'),
    ('Trainer MVP', 'constraint', 'phase2_private', 'trainer_registration_tokens_token_hash_check', 'trainer_registration_tokens'),
    ('Trainer MVP', 'index', 'public', 'trainer_sessions_public_schedule_idx', 'trainer_sessions'),
    ('Trainer MVP', 'index', 'public', 'trainer_sessions_series_date_key', 'trainer_sessions'),
    ('Trainer MVP', 'index', 'public', 'trainer_registrations_session_status_idx', 'trainer_registrations'),
    ('Trainer MVP', 'policy', 'public', 'trainer_sessions_executor_all', 'trainer_sessions'),
    ('Trainer MVP', 'policy', 'public', 'trainer_series_executor_all', 'trainer_series'),
    ('Trainer MVP', 'policy', 'public', 'trainer_registrations_executor_all', 'trainer_registrations'),
    ('Trainer MVP', 'policy', 'phase2_private', 'trainer_tokens_executor_all', 'trainer_registration_tokens'),
    ('Trainer MVP', 'trigger', 'public', 'trainer_registrations_capacity_guard', 'trainer_registrations'),
    ('Trainer MVP', 'trigger', 'public', 'phase2b_pilot_write_gate_trainer_series', 'trainer_series'),
    ('Trainer MVP', 'trigger', 'public', 'phase2b_pilot_write_gate_trainer_sessions', 'trainer_sessions'),
    ('Trainer MVP', 'trigger', 'public', 'phase2b_pilot_write_gate_trainer_registrations', 'trainer_registrations'),
    ('Trainer MVP', 'trigger', 'phase2_private', 'phase2b_pilot_write_gate_trainer_tokens', 'trainer_registration_tokens'),
    ('Trainer MVP', 'function', 'phase2_private', 'guard_trainer_session_capacity', NULL),
    ('Trainer MVP', 'function', 'phase2_private', 'guard_trainer_registration_capacity', NULL),
    ('Trainer MVP', 'function', 'phase2_private', 'require_active_trainer', NULL),
    ('Trainer MVP', 'function', 'phase2_private', 'create_trainer_session', NULL),
    ('Trainer MVP', 'function', 'phase2_private', 'materialize_trainer_series', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_public_sessions', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_book_session', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_cancel_registration', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_create_session', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_list_sessions', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_list_registrations', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_create_series', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_extend_series', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_cancel_series', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_cancel_session', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_set_capacity', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_reschedule_session', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_complete_session', NULL),
    ('Trainer MVP', 'function', 'public', 'trainer_owner_set_registration_status', NULL),
    ('Trainer MVP', 'constraint', 'public', 'trainer_sessions_no_overlap', 'trainer_sessions'),
    ('Trainer MVP', 'trigger', 'public', 'trainer_sessions_capacity_guard', 'trainer_sessions'),
    ('Trainer series listing', 'function', 'public', 'trainer_owner_list_series', NULL)
),
evidence AS (
  SELECT
    expected.*,
    CASE expected.marker_kind
      WHEN 'table' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_class AS c
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = expected.schema_name
          AND c.relname = expected.object_name
          AND c.relkind IN ('r', 'p')
      )
      WHEN 'rls_enabled' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_class AS c
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = expected.schema_name
          AND c.relname = expected.object_name
          AND c.relkind IN ('r', 'p')
          AND c.relrowsecurity
      )
      WHEN 'column' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_attribute AS a
        JOIN pg_catalog.pg_class AS c ON c.oid = a.attrelid
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = expected.schema_name
          AND c.relname = expected.parent_name
          AND a.attname = expected.object_name
          AND a.attnum > 0
          AND NOT a.attisdropped
      )
      WHEN 'constraint' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_constraint AS con
        JOIN pg_catalog.pg_class AS c ON c.oid = con.conrelid
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = expected.schema_name
          AND c.relname = expected.parent_name
          AND con.conname = expected.object_name
          AND con.convalidated
      )
      WHEN 'function' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_proc AS p
        JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
        WHERE n.nspname = expected.schema_name
          AND p.proname = expected.object_name
      )
      WHEN 'function_output' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_proc AS p
        JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
        WHERE n.nspname = expected.schema_name
          AND p.proname = expected.parent_name
          AND pg_catalog.pg_get_function_result(p.oid) LIKE
              '%' || expected.object_name || '%'
      )
      WHEN 'extension' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_extension AS e
        WHERE e.extname = expected.object_name
      )
      WHEN 'index' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_index AS idx
        JOIN pg_catalog.pg_class AS table_class ON table_class.oid = idx.indrelid
        JOIN pg_catalog.pg_namespace AS n ON n.oid = table_class.relnamespace
        JOIN pg_catalog.pg_class AS index_class ON index_class.oid = idx.indexrelid
        WHERE n.nspname = expected.schema_name
          AND table_class.relname = expected.parent_name
          AND index_class.relname = expected.object_name
          AND idx.indisvalid
      )
      WHEN 'policy' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_policy AS p
        JOIN pg_catalog.pg_class AS c ON c.oid = p.polrelid
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = expected.schema_name
          AND c.relname = expected.parent_name
          AND p.polname = expected.object_name
      )
      WHEN 'trigger' THEN EXISTS (
        SELECT 1
        FROM pg_catalog.pg_trigger AS t
        JOIN pg_catalog.pg_class AS c ON c.oid = t.tgrelid
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = expected.schema_name
          AND c.relname = expected.parent_name
          AND t.tgname = expected.object_name
          AND NOT t.tgisinternal
          AND t.tgenabled = 'O'
      )
      WHEN 'role' THEN EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles AS r
        WHERE r.rolname = expected.object_name
      )
      ELSE false
    END AS marker_present
  FROM expected
)
SELECT
  feature,
  count(*) AS markers_checked,
  count(*) FILTER (WHERE marker_present) AS markers_present,
  count(*) FILTER (WHERE NOT marker_present) AS markers_absent,
  CASE
    WHEN bool_and(marker_present) THEN 'Applied'
    WHEN NOT bool_or(marker_present) THEN 'Absent'
    ELSE 'Unknown'
  END AS schema_fingerprint_status,
  'Fingerprint only; not a migration-history record' AS interpretation
FROM evidence
GROUP BY feature
ORDER BY feature;

COMMIT;
