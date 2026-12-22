-- SQL Editor-compatible, SELECT-only evidence for the Public Booking Policy
-- migration's hosted predecessor contract. No application rows are read.
-- Function definitions are code; inspect for embedded secrets before sharing.
WITH
target_function AS (
  SELECT p.oid, p.proowner, p.prolang, p.prosecdef, p.proconfig,
         p.proacl, p.prokind,
         pg_catalog.pg_get_function_result(p.oid) AS result_signature,
         pg_catalog.pg_get_function_identity_arguments(p.oid) AS identity_arguments,
         pg_catalog.pg_get_functiondef(p.oid) AS definition
  FROM pg_catalog.pg_proc AS p
  WHERE p.oid = pg_catalog.to_regprocedure('public.public_booking_catalog(text)')
),
evidence(section, object_name, evidence_state, details) AS (
  SELECT
    'target',
    'connection',
    'OBSERVED',
    pg_catalog.jsonb_build_object(
      'database', current_database(),
      'user', current_user,
      'server_version_num', current_setting('server_version_num'),
      'transaction_read_only', current_setting('transaction_read_only')
    )

  UNION ALL
  SELECT
    'source_column',
    'public.profiles.cancellation_notice_hours',
    CASE WHEN a.attnum IS NULL THEN 'ABSENT' ELSE 'PRESENT' END,
    pg_catalog.jsonb_build_object(
      'type', CASE WHEN a.attnum IS NOT NULL
        THEN pg_catalog.format_type(a.atttypid, a.atttypmod) END,
      'not_null', a.attnotnull,
      'default', CASE WHEN d.oid IS NOT NULL
        THEN pg_catalog.pg_get_expr(d.adbin, d.adrelid) END,
      'select_privileges_effective',
        CASE WHEN pg_catalog.to_regrole('booking_executor') IS NOT NULL
               AND pg_catalog.to_regclass('public.profiles') IS NOT NULL
               AND a.attnum IS NOT NULL
          THEN pg_catalog.has_column_privilege(
            'booking_executor', 'public.profiles',
            'cancellation_notice_hours', 'SELECT')
        END
    )
  FROM (SELECT 1) AS one
  LEFT JOIN pg_catalog.pg_attribute AS a
    ON a.attrelid = pg_catalog.to_regclass('public.profiles')
   AND a.attname = 'cancellation_notice_hours'
   AND a.attnum > 0 AND NOT a.attisdropped
  LEFT JOIN pg_catalog.pg_attrdef AS d
    ON d.adrelid = a.attrelid AND d.adnum = a.attnum

  UNION ALL
  SELECT
    'constraint',
    c.conname,
    CASE WHEN c.convalidated THEN 'VALIDATED' ELSE 'NOT_VALIDATED' END,
    pg_catalog.jsonb_build_object(
      'type', c.contype,
      'definition', pg_catalog.pg_get_constraintdef(c.oid, true),
      'deferrable', c.condeferrable,
      'initially_deferred', c.condeferred
    )
  FROM pg_catalog.pg_constraint AS c
  WHERE c.conrelid = pg_catalog.to_regclass('public.profiles')
    AND c.conname = 'profiles_cancellation_notice_hours_check'

  UNION ALL
  SELECT
    'function',
    'public.public_booking_catalog(text)',
    CASE WHEN f.oid IS NULL THEN 'ABSENT' ELSE 'PRESENT' END,
    pg_catalog.jsonb_build_object(
      'result_signature', f.result_signature,
      'identity_arguments', f.identity_arguments,
      'language', l.lanname,
      'owner', pg_catalog.pg_get_userbyid(f.proowner),
      'security_definer', f.prosecdef,
      'configuration', f.proconfig,
      'definition', f.definition,
      'effective_execute', pg_catalog.jsonb_build_object(
        'anon', CASE WHEN pg_catalog.to_regrole('anon') IS NOT NULL
          THEN pg_catalog.has_function_privilege(
            'anon', f.oid, 'EXECUTE') END,
        'authenticated', CASE WHEN pg_catalog.to_regrole('authenticated') IS NOT NULL
          THEN pg_catalog.has_function_privilege(
            'authenticated', f.oid, 'EXECUTE') END,
        'booking_api', CASE WHEN pg_catalog.to_regrole('booking_api') IS NOT NULL
          THEN pg_catalog.has_function_privilege(
            'booking_api', f.oid, 'EXECUTE') END
      ),
      'direct_acl', COALESCE((
        SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
          'grantee', CASE WHEN acl.grantee = 0 THEN 'PUBLIC'
            ELSE grantee.rolname END,
          'grantor', grantor.rolname,
          'privilege', acl.privilege_type,
          'grantable', acl.is_grantable
        ) ORDER BY acl.grantee, acl.privilege_type)
        FROM pg_catalog.aclexplode(
          COALESCE(f.proacl, pg_catalog.acldefault('f', f.proowner))
        ) AS acl
        LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
        LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
      ), '[]'::jsonb)
    )
  FROM (SELECT 1) AS one
  LEFT JOIN target_function AS f ON true
  LEFT JOIN pg_catalog.pg_language AS l ON l.oid = f.prolang

  UNION ALL
  SELECT
    'function_dependency',
    pg_catalog.pg_describe_object(d.classid, d.objid, d.objsubid),
    'DEPENDS_ON_FUNCTION',
    pg_catalog.jsonb_build_object('dependency_type', d.deptype)
  FROM target_function AS f
  JOIN pg_catalog.pg_depend AS d
    ON d.refclassid = 'pg_catalog.pg_proc'::regclass
   AND d.refobjid = f.oid
   AND d.deptype <> 'i'

  UNION ALL
  SELECT
    'security_boundary',
    'public.profiles',
    CASE WHEN c.relrowsecurity THEN 'RLS_ENABLED' ELSE 'RLS_DISABLED' END,
    pg_catalog.jsonb_build_object(
      'force_rls', c.relforcerowsecurity,
      'effective_select_booking_executor',
        CASE WHEN pg_catalog.to_regrole('booking_executor') IS NOT NULL
          THEN pg_catalog.has_table_privilege(
            'booking_executor', c.oid, 'SELECT') END
    )
  FROM pg_catalog.pg_class AS c
  WHERE c.oid = pg_catalog.to_regclass('public.profiles')

  UNION ALL
  SELECT
    'policy',
    p.policyname,
    p.cmd,
    pg_catalog.jsonb_build_object(
      'roles', p.roles,
      'using', p.qual,
      'with_check', p.with_check
    )
  FROM pg_catalog.pg_policies AS p
  WHERE p.schemaname = 'public' AND p.tablename = 'profiles'

  UNION ALL
  SELECT
    'role',
    r.rolname,
    'PRESENT',
    pg_catalog.jsonb_build_object(
      'login', r.rolcanlogin,
      'superuser', r.rolsuper,
      'bypass_rls', r.rolbypassrls,
      'inherit', r.rolinherit,
      'create_role', r.rolcreaterole,
      'create_database', r.rolcreatedb,
      'effective_public_schema_create',
        CASE WHEN r.rolname = 'booking_executor'
          THEN pg_catalog.has_schema_privilege(r.oid, 'public', 'CREATE') END
    )
  FROM pg_catalog.pg_roles AS r
  WHERE r.rolname IN ('postgres', 'supabase_admin', 'booking_executor', 'booking_api')

  UNION ALL
  SELECT
    'role_membership',
    parent.rolname || ' -> ' || member.rolname,
    'PRESENT',
    pg_catalog.jsonb_build_object(
      'grantor', grantor.rolname,
      'admin_option', m.admin_option,
      'inherit_option', pg_catalog.to_jsonb(m)->'inherit_option',
      'set_option', pg_catalog.to_jsonb(m)->'set_option'
    )
  FROM pg_catalog.pg_auth_members AS m
  JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
  JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
  JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
  WHERE parent.rolname = 'booking_executor'
     OR member.rolname IN ('postgres', 'booking_executor')

  UNION ALL
  SELECT
    'migration_history',
    'supabase_migrations.schema_migrations',
    CASE WHEN c.oid IS NULL THEN 'RELATION_ABSENT'
         WHEN v.attnum IS NULL THEN 'VERSION_COLUMN_ABSENT'
         ELSE 'RELATION_AND_VERSION_COLUMN_PRESENT' END,
    pg_catalog.jsonb_build_object(
      'version_type', CASE WHEN v.attnum IS NOT NULL
        THEN pg_catalog.format_type(v.atttypid, v.atttypmod) END,
      'history_rows_read', false
    )
  FROM (SELECT 1) AS one
  LEFT JOIN pg_catalog.pg_namespace AS n
    ON n.nspname = 'supabase_migrations'
  LEFT JOIN pg_catalog.pg_class AS c
    ON c.relnamespace = n.oid AND c.relname = 'schema_migrations'
  LEFT JOIN pg_catalog.pg_attribute AS v
    ON v.attrelid = c.oid AND v.attname = 'version'
   AND v.attnum > 0 AND NOT v.attisdropped
)
SELECT section, object_name, evidence_state, details
FROM evidence
ORDER BY section, object_name, evidence_state;
