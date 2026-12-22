-- Supabase SQL Editor-compatible metadata inventory.
-- SELECT statements only. No psql commands, DDL, settings, or application-row reads.
-- Scope: public, phase2_private, supabase_migrations, and auth.uid() metadata.
-- Function definitions are schema code; inspect for embedded secrets before sharing.
--
-- Fingerprints are evidence markers, not migration-status conclusions. In
-- particular, object presence does not prove which migration created an object.
WITH
target_schemas(schema_name) AS (
  VALUES ('public'::name), ('phase2_private'::name),
         ('supabase_migrations'::name), ('auth'::name)
),
scoped_relations AS (
  SELECT n.oid AS schema_oid, n.nspname, c.oid AS relation_oid,
         c.relname, c.relkind, c.relowner, c.relrowsecurity,
         c.relforcerowsecurity, c.relacl
  FROM pg_catalog.pg_class AS c
  JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
  JOIN target_schemas AS s ON s.schema_name = n.nspname
  WHERE c.relkind IN ('r', 'p', 'v', 'm', 'S')
),
catalog_function AS (
  SELECT p.oid, p.proowner, p.prosecdef, p.proconfig,
         pg_catalog.pg_get_function_result(p.oid) AS result_signature,
         pg_catalog.pg_get_functiondef(p.oid) AS definition
  FROM pg_catalog.pg_proc AS p
  WHERE p.oid = pg_catalog.to_regprocedure('public.public_booking_catalog(text)')
    AND p.prokind = 'f'
),
release_markers(migration_name, marker_name, is_present, is_prerequisite) AS (
  SELECT '20260930193000_business_customer_information',
         marker.marker_name, marker.is_present, false
  FROM (VALUES
    ('profiles.city column',
      EXISTS (SELECT 1 FROM pg_catalog.pg_attribute
              WHERE attrelid = pg_catalog.to_regclass('public.profiles')
                AND attname = 'city' AND attnum > 0 AND NOT attisdropped)),
    ('profiles.customer_information column',
      EXISTS (SELECT 1 FROM pg_catalog.pg_attribute
              WHERE attrelid = pg_catalog.to_regclass('public.profiles')
                AND attname = 'customer_information'
                AND attnum > 0 AND NOT attisdropped)),
    ('profiles_city_length constraint',
      EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
              WHERE conrelid = pg_catalog.to_regclass('public.profiles')
                AND conname = 'profiles_city_length')),
    ('profiles_customer_information_length constraint',
      EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
              WHERE conrelid = pg_catalog.to_regclass('public.profiles')
                AND conname = 'profiles_customer_information_length')),
    ('profiles_address_length constraint',
      EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
              WHERE conrelid = pg_catalog.to_regclass('public.profiles')
                AND conname = 'profiles_address_length')),
    ('public_booking_catalog(text) function',
      EXISTS (SELECT 1 FROM catalog_function)),
    ('catalog city output',
      EXISTS (SELECT 1 FROM catalog_function
              WHERE result_signature LIKE '%city text%')),
    ('catalog customer_information output',
      EXISTS (SELECT 1 FROM catalog_function
              WHERE result_signature LIKE '%customer_information text%'))
  ) AS marker(marker_name, is_present)
  UNION ALL
  SELECT '20260930220000_public_booking_policy',
         marker.marker_name, marker.is_present, marker.is_prerequisite
  FROM (VALUES
    ('public_booking_catalog(text) function',
      EXISTS (SELECT 1 FROM catalog_function),
      false),
    ('predecessor city output',
      EXISTS (SELECT 1 FROM catalog_function
              WHERE result_signature LIKE '%city text%'),
      false),
    ('predecessor customer_information output',
      EXISTS (SELECT 1 FROM catalog_function
              WHERE result_signature LIKE '%customer_information text%'),
      false),
    ('catalog cancellation_notice_hours output',
      EXISTS (SELECT 1 FROM catalog_function
              WHERE result_signature LIKE '%cancellation_notice_hours integer%'),
      false),
    ('catalog definition reads profiles.cancellation_notice_hours',
      EXISTS (SELECT 1 FROM catalog_function
              WHERE definition LIKE '%p.cancellation_notice_hours%'),
      false),
    ('profiles.cancellation_notice_hours prerequisite column',
      EXISTS (SELECT 1 FROM pg_catalog.pg_attribute
              WHERE attrelid = pg_catalog.to_regclass('public.profiles')
                AND attname = 'cancellation_notice_hours'
                AND attnum > 0 AND NOT attisdropped),
      true)
  ) AS marker(marker_name, is_present, is_prerequisite)
  UNION ALL
  SELECT '20261029120000_business_type',
         marker.marker_name, marker.is_present, false
  FROM (VALUES
    ('profiles.business_type column',
      EXISTS (SELECT 1 FROM pg_catalog.pg_attribute
              WHERE attrelid = pg_catalog.to_regclass('public.profiles')
                AND attname = 'business_type' AND attnum > 0 AND NOT attisdropped)),
    ('profiles_business_type_check constraint',
      EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
              WHERE conrelid = pg_catalog.to_regclass('public.profiles')
                AND conname = 'profiles_business_type_check'
                AND contype = 'c' AND convalidated)),
    ('public.public_business_type(text)',
      pg_catalog.to_regprocedure('public.public_business_type(text)') IS NOT NULL),
    ('business-type appointment guard function',
      pg_catalog.to_regprocedure('phase2_private.guard_business_type_appointment_write()') IS NOT NULL),
    ('appointments_business_type_booking_guard trigger',
      EXISTS (SELECT 1 FROM pg_catalog.pg_trigger
              WHERE tgrelid = pg_catalog.to_regclass('public.appointments')
                AND tgname = 'appointments_business_type_booking_guard'
                AND NOT tgisinternal))
  ) AS marker(marker_name, is_present)
  UNION ALL
  SELECT '20261029160000_platform_admin_mvp',
         marker.marker_name, marker.is_present, false
  FROM (VALUES
    ('profiles.business_status column',
      EXISTS (SELECT 1 FROM pg_catalog.pg_attribute
              WHERE attrelid = pg_catalog.to_regclass('public.profiles')
                AND attname = 'business_status' AND attnum > 0 AND NOT attisdropped)),
    ('profiles_business_status_check constraint',
      EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
              WHERE conrelid = pg_catalog.to_regclass('public.profiles')
                AND conname = 'profiles_business_status_check'
                AND contype = 'c' AND convalidated)),
    ('phase2_private.platform_admins relation',
      pg_catalog.to_regclass('phase2_private.platform_admins') IS NOT NULL),
    ('phase2_private.platform_admin_audit_log relation',
      pg_catalog.to_regclass('phase2_private.platform_admin_audit_log') IS NOT NULL),
    ('public.platform_admin_check()',
      pg_catalog.to_regprocedure('public.platform_admin_check()') IS NOT NULL),
    ('public.platform_admin_create_business(uuid,text,text,text)',
      pg_catalog.to_regprocedure('public.platform_admin_create_business(uuid,text,text,text)') IS NOT NULL),
    ('public.platform_admin_set_business_status(uuid,text)',
      pg_catalog.to_regprocedure('public.platform_admin_set_business_status(uuid,text)') IS NOT NULL),
    ('business-status appointment guard function',
      pg_catalog.to_regprocedure('phase2_private.guard_business_status_booking_write()') IS NOT NULL)
  ) AS marker(marker_name, is_present)
  UNION ALL
  SELECT '20261030110000_trainer_sessions_mvp',
         marker.marker_name, marker.is_present, false
  FROM (VALUES
    ('public.trainer_series relation',
      pg_catalog.to_regclass('public.trainer_series') IS NOT NULL),
    ('public.trainer_sessions relation',
      pg_catalog.to_regclass('public.trainer_sessions') IS NOT NULL),
    ('public.trainer_registrations relation',
      pg_catalog.to_regclass('public.trainer_registrations') IS NOT NULL),
    ('phase2_private.trainer_registration_tokens relation',
      pg_catalog.to_regclass('phase2_private.trainer_registration_tokens') IS NOT NULL),
    ('trainer_sessions_no_overlap constraint',
      EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
              WHERE conrelid = pg_catalog.to_regclass('public.trainer_sessions')
                AND conname = 'trainer_sessions_no_overlap'
                AND contype = 'x' AND convalidated)),
    ('trainer_sessions_capacity_guard trigger',
      EXISTS (SELECT 1 FROM pg_catalog.pg_trigger
              WHERE tgrelid = pg_catalog.to_regclass('public.trainer_sessions')
                AND tgname = 'trainer_sessions_capacity_guard'
                AND NOT tgisinternal)),
    ('trainer_registrations_capacity_guard trigger',
      EXISTS (SELECT 1 FROM pg_catalog.pg_trigger
              WHERE tgrelid = pg_catalog.to_regclass('public.trainer_registrations')
                AND tgname = 'trainer_registrations_capacity_guard'
                AND NOT tgisinternal))
  ) AS marker(marker_name, is_present)
  UNION ALL
  SELECT '20261030140000_trainer_series_listing',
         marker.marker_name, marker.is_present, false
  FROM (VALUES
    ('public.trainer_owner_list_series()',
      pg_catalog.to_regprocedure('public.trainer_owner_list_series()') IS NOT NULL)
  ) AS marker(marker_name, is_present)
),
marker_summary AS (
  SELECT migration_name,
         count(*) FILTER (WHERE NOT is_prerequisite) AS marker_count,
         count(*) FILTER (WHERE NOT is_prerequisite AND is_present) AS present_count,
         count(*) FILTER (WHERE is_prerequisite AND is_present) AS prerequisite_present_count,
         count(*) FILTER (WHERE is_prerequisite) AS prerequisite_count
  FROM release_markers
  GROUP BY migration_name
),
inventory AS (
  SELECT 'target'::text AS section,
         current_database()::text AS object_name,
         'INSPECT_TARGET_AND_PRIVILEGES'::text AS evidence_state,
         pg_catalog.jsonb_build_object(
           'database', current_database(),
           'current_role', current_user,
           'session_role', session_user,
           'server_version', current_setting('server_version'),
           'current_user_is_superuser',
             (SELECT rolsuper FROM pg_catalog.pg_roles WHERE rolname = current_user),
           'bypasses_rls',
             (SELECT rolbypassrls FROM pg_catalog.pg_roles WHERE rolname = current_user),
           'execution_role_class', CASE
             WHEN (SELECT rolsuper FROM pg_catalog.pg_roles WHERE rolname = current_user)
               THEN 'PRIVILEGED_CATALOG_EXECUTION'
             ELSE 'NON_SUPERUSER_CATALOG_EXECUTION' END,
           'least_privilege_permissions_proven', false
         ) AS details

  UNION ALL
  SELECT 'database_grant', db.datname,
         CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
         pg_catalog.jsonb_build_object(
           'owner', pg_catalog.pg_get_userbyid(db.datdba),
           'grantor', grantor.rolname,
           'privilege', acl.privilege_type,
           'grantable', acl.is_grantable,
           'allow_connections', db.datallowconn,
           'connection_limit', db.datconnlimit,
           'encoding', pg_catalog.pg_encoding_to_char(db.encoding),
           'collation', db.datcollate,
           'character_type', db.datctype
         )
  FROM pg_catalog.pg_database AS db
  CROSS JOIN LATERAL pg_catalog.aclexplode(
    COALESCE(db.datacl, pg_catalog.acldefault('d', db.datdba))
  ) AS acl
  LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
  LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
  WHERE db.datname = current_database()

  UNION ALL
  SELECT 'schema', n.nspname, 'PRESENT',
         pg_catalog.jsonb_build_object('owner', pg_catalog.pg_get_userbyid(n.nspowner),
           'acl', n.nspacl)
  FROM pg_catalog.pg_namespace AS n
  JOIN target_schemas AS s ON s.schema_name = n.nspname

  UNION ALL
  SELECT 'schema_grant', n.nspname,
         CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
         pg_catalog.jsonb_build_object(
           'grantor', grantor.rolname,
           'privilege', acl.privilege_type,
           'grantable', acl.is_grantable
         )
  FROM pg_catalog.pg_namespace AS n
  JOIN target_schemas AS s ON s.schema_name = n.nspname
  CROSS JOIN LATERAL pg_catalog.aclexplode(
    COALESCE(n.nspacl, pg_catalog.acldefault('n', n.nspowner))
  ) AS acl
  LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
  LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor

  UNION ALL
  SELECT 'relation', nspname || '.' || relname,
         CASE WHEN relrowsecurity THEN 'RLS_ENABLED' ELSE 'RLS_DISABLED' END,
         pg_catalog.jsonb_build_object(
           'kind', CASE relkind WHEN 'r' THEN 'table' WHEN 'p' THEN 'partitioned_table'
                               WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized_view'
                               ELSE 'sequence' END,
           'owner', pg_catalog.pg_get_userbyid(relowner),
           'rls_enabled', relrowsecurity,
           'rls_forced', relforcerowsecurity,
           'view_definition', CASE WHEN relkind IN ('v', 'm')
             THEN pg_catalog.pg_get_viewdef(relation_oid, true) END
         )
  FROM scoped_relations

  UNION ALL
  SELECT 'sequence', r.nspname || '.' || r.relname, 'DEFINITION',
         pg_catalog.jsonb_build_object(
           'data_type', pg_catalog.format_type(s.seqtypid, NULL),
           'start', s.seqstart,
           'increment', s.seqincrement,
           'minimum', s.seqmin,
           'maximum', s.seqmax,
           'cache', s.seqcache,
           'cycle', s.seqcycle
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_sequence AS s ON s.seqrelid = r.relation_oid

  UNION ALL
  SELECT 'column', r.nspname || '.' || r.relname || '.' || a.attname,
         'DEFINITION',
         pg_catalog.jsonb_build_object(
           'position', a.attnum,
           'type', pg_catalog.format_type(a.atttypid, a.atttypmod),
           'not_null', a.attnotnull,
           'default', pg_catalog.pg_get_expr(d.adbin, d.adrelid, true),
           'identity', a.attidentity,
           'generated', a.attgenerated,
           'collation', CASE WHEN a.attcollation = 0 THEN NULL
             ELSE pg_catalog.quote_ident(collns.nspname) || '.' ||
               pg_catalog.quote_ident(coll.collname) END,
           'comment', pg_catalog.col_description(r.relation_oid, a.attnum)
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_attribute AS a ON a.attrelid = r.relation_oid
  LEFT JOIN pg_catalog.pg_attrdef AS d
    ON d.adrelid = a.attrelid AND d.adnum = a.attnum
  LEFT JOIN pg_catalog.pg_collation AS coll ON coll.oid = a.attcollation
  LEFT JOIN pg_catalog.pg_namespace AS collns ON collns.oid = coll.collnamespace
  WHERE a.attnum > 0 AND NOT a.attisdropped AND r.relkind <> 'S'

  UNION ALL
  SELECT 'type', n.nspname || '.' || t.typname,
         CASE t.typtype WHEN 'd' THEN 'DOMAIN' WHEN 'e' THEN 'ENUM'
                        WHEN 'c' THEN 'COMPOSITE' ELSE t.typtype::text END,
         pg_catalog.jsonb_build_object(
           'owner', pg_catalog.pg_get_userbyid(t.typowner),
           'domain_base_type', CASE WHEN t.typtype = 'd'
             THEN pg_catalog.format_type(t.typbasetype, t.typtypmod) END,
           'domain_not_null', CASE WHEN t.typtype = 'd' THEN t.typnotnull END,
           'domain_default', CASE WHEN t.typtype = 'd' AND t.typdefaultbin IS NOT NULL
             THEN pg_catalog.pg_get_expr(t.typdefaultbin, 0) END,
           'enum_labels', CASE WHEN t.typtype = 'e' THEN (
             SELECT pg_catalog.jsonb_agg(en.enumlabel ORDER BY en.enumsortorder)
             FROM pg_catalog.pg_enum AS en WHERE en.enumtypid = t.oid
           ) END,
           'comment', pg_catalog.obj_description(t.oid, 'pg_type')
         )
  FROM pg_catalog.pg_type AS t
  JOIN pg_catalog.pg_namespace AS n ON n.oid = t.typnamespace
  WHERE t.typtype IN ('d', 'e', 'c')
    AND (
      n.nspname IN ('public', 'phase2_private', 'supabase_migrations', 'auth')
      OR EXISTS (
        SELECT 1 FROM scoped_relations AS r
        JOIN pg_catalog.pg_attribute AS a ON a.attrelid = r.relation_oid
        WHERE a.atttypid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
      )
    )

  UNION ALL
    SELECT 'type_grant', n.nspname || '.' || t.typname,
           CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
           pg_catalog.jsonb_build_object(
             'grantor', grantor.rolname,
             'privilege', acl.privilege_type,
             'grantable', acl.is_grantable
           )
    FROM pg_catalog.pg_type AS t
    JOIN pg_catalog.pg_namespace AS n ON n.oid = t.typnamespace
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(t.typacl, pg_catalog.acldefault('T', t.typowner))
    ) AS acl
    LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
    LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
    WHERE t.typtype IN ('d', 'e', 'c')
      AND (
        n.nspname IN ('public', 'phase2_private', 'supabase_migrations', 'auth')
        OR EXISTS (
          SELECT 1 FROM scoped_relations AS r
          JOIN pg_catalog.pg_attribute AS a ON a.attrelid = r.relation_oid
          WHERE a.atttypid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
        )
      )

    UNION ALL
    SELECT 'type_constraint', n.nspname || '.' || t.typname || '.' || con.conname,
         CASE WHEN con.convalidated THEN 'VALIDATED' ELSE 'NOT_VALIDATED' END,
         pg_catalog.jsonb_build_object(
           'definition', pg_catalog.pg_get_constraintdef(con.oid, true),
           'deferrable', con.condeferrable,
           'initially_deferred', con.condeferred
         )
  FROM pg_catalog.pg_constraint AS con
  JOIN pg_catalog.pg_type AS t ON t.oid = con.contypid
  JOIN pg_catalog.pg_namespace AS n ON n.oid = t.typnamespace
  WHERE con.contypid <> 0
    AND (
      n.nspname IN ('public', 'phase2_private', 'supabase_migrations', 'auth')
      OR EXISTS (
        SELECT 1 FROM scoped_relations AS r
        JOIN pg_catalog.pg_attribute AS a ON a.attrelid = r.relation_oid
        WHERE a.atttypid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
      )
    )

  UNION ALL
  SELECT 'constraint', r.nspname || '.' || r.relname || '.' || con.conname,
         CASE WHEN con.convalidated THEN 'VALIDATED' ELSE 'NOT_VALIDATED' END,
         pg_catalog.jsonb_build_object(
           'type', con.contype,
           'definition', pg_catalog.pg_get_constraintdef(con.oid, true),
           'deferrable', con.condeferrable,
           'initially_deferred', con.condeferred,
           'inheritance_count', con.coninhcount
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_constraint AS con ON con.conrelid = r.relation_oid

  UNION ALL
  SELECT 'index', r.nspname || '.' || r.relname || '.' || idxrel.relname,
         CASE WHEN i.indisvalid AND i.indisready THEN 'VALID_READY' ELSE 'INVALID_OR_NOT_READY' END,
         pg_catalog.jsonb_build_object(
           'definition', pg_catalog.pg_get_indexdef(i.indexrelid),
           'unique', i.indisunique,
           'primary', i.indisprimary,
           'exclusion', i.indisexclusion,
           'immediate', i.indimmediate,
           'valid', i.indisvalid,
           'ready', i.indisready,
           'replica_identity', i.indisreplident
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_index AS i ON i.indrelid = r.relation_oid
  JOIN pg_catalog.pg_class AS idxrel ON idxrel.oid = i.indexrelid

  UNION ALL
  SELECT 'rls_policy', r.nspname || '.' || r.relname || '.' || pol.polname,
         'POLICY',
         pg_catalog.jsonb_build_object(
           'command', pol.polcmd,
           'permissive', pol.polpermissive,
           'roles', COALESCE((
             SELECT pg_catalog.jsonb_agg(
               CASE WHEN role_oid = 0 THEN 'PUBLIC'
                    ELSE pg_catalog.pg_get_userbyid(role_oid) END
               ORDER BY role_oid)
             FROM unnest(pol.polroles) AS role_oid
           ), '[]'::jsonb),
           'using', pg_catalog.pg_get_expr(pol.polqual, pol.polrelid, true),
           'with_check', pg_catalog.pg_get_expr(pol.polwithcheck, pol.polrelid, true)
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_policy AS pol ON pol.polrelid = r.relation_oid

  UNION ALL
  SELECT 'function', n.nspname || '.' || p.proname || '(' ||
           pg_catalog.pg_get_function_identity_arguments(p.oid) || ')',
         CASE WHEN p.prosecdef THEN 'SECURITY_DEFINER' ELSE 'INVOKER' END,
         pg_catalog.jsonb_build_object(
           'kind', p.prokind,
           'language', lang.lanname,
           'owner', pg_catalog.pg_get_userbyid(p.proowner),
           'security_definer', p.prosecdef,
           'strict', p.proisstrict,
           'volatility', p.provolatile,
           'parallel', p.proparallel,
           'arguments', pg_catalog.pg_get_function_arguments(p.oid),
           'result', pg_catalog.pg_get_function_result(p.oid),
           'configuration', p.proconfig,
           'definition', pg_catalog.pg_get_functiondef(p.oid),
           'comment', pg_catalog.obj_description(p.oid, 'pg_proc')
         )
  FROM pg_catalog.pg_proc AS p
  JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
  JOIN pg_catalog.pg_language AS lang ON lang.oid = p.prolang
  WHERE (n.nspname IN ('public', 'phase2_private') AND p.prokind IN ('f', 'p'))
     OR (n.nspname = 'auth' AND p.proname = 'uid' AND p.prokind = 'f')

  UNION ALL
  SELECT 'trigger', r.nspname || '.' || r.relname || '.' || t.tgname,
         CASE t.tgenabled WHEN 'O' THEN 'ENABLED_ORIGIN'
                          WHEN 'D' THEN 'DISABLED'
                          WHEN 'R' THEN 'ENABLED_REPLICA'
                          ELSE 'ENABLED_ALWAYS' END,
         pg_catalog.jsonb_build_object(
           'internal', t.tgisinternal,
           'definition', pg_catalog.pg_get_triggerdef(t.oid, true),
           'function', pn.nspname || '.' || pp.proname || '(' ||
             pg_catalog.pg_get_function_identity_arguments(pp.oid) || ')'
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_trigger AS t ON t.tgrelid = r.relation_oid
  JOIN pg_catalog.pg_proc AS pp ON pp.oid = t.tgfoid
  JOIN pg_catalog.pg_namespace AS pn ON pn.oid = pp.pronamespace

  UNION ALL
  SELECT 'object_grant', r.nspname || '.' || r.relname,
         CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
         pg_catalog.jsonb_build_object(
           'grantor', grantor.rolname,
           'privilege', acl.privilege_type,
           'grantable', acl.is_grantable
         )
  FROM scoped_relations AS r
  CROSS JOIN LATERAL pg_catalog.aclexplode(
    COALESCE(r.relacl, pg_catalog.acldefault(
      CASE WHEN r.relkind = 'S' THEN 'S'::"char" ELSE 'r'::"char" END,
      r.relowner
    ))
  ) AS acl
  LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
  LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor

  UNION ALL
  SELECT 'column_grant', r.nspname || '.' || r.relname || '.' || a.attname,
         CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
         pg_catalog.jsonb_build_object(
           'grantor', grantor.rolname,
           'privilege', acl.privilege_type,
           'grantable', acl.is_grantable
         )
  FROM scoped_relations AS r
  JOIN pg_catalog.pg_attribute AS a ON a.attrelid = r.relation_oid
  CROSS JOIN LATERAL pg_catalog.aclexplode(a.attacl) AS acl
  LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
  LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
  WHERE a.attnum > 0 AND NOT a.attisdropped AND a.attacl IS NOT NULL

  UNION ALL
  SELECT 'function_grant',
         n.nspname || '.' || p.proname || '(' ||
           pg_catalog.pg_get_function_identity_arguments(p.oid) || ')',
         CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
         pg_catalog.jsonb_build_object(
           'grantor', grantor.rolname,
           'privilege', acl.privilege_type,
           'grantable', acl.is_grantable
         )
  FROM pg_catalog.pg_proc AS p
  JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
  CROSS JOIN LATERAL pg_catalog.aclexplode(
    COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
  ) AS acl
  LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
  LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
  WHERE (n.nspname IN ('public', 'phase2_private') AND p.prokind IN ('f', 'p'))
     OR (n.nspname = 'auth' AND p.proname = 'uid' AND p.prokind = 'f')

  UNION ALL
  SELECT 'role', r.rolname,
         CASE WHEN r.rolsuper THEN 'SUPERUSER' ELSE 'ROLE' END,
         pg_catalog.jsonb_build_object(
           'can_login', r.rolcanlogin,
           'create_db', r.rolcreatedb,
           'create_role', r.rolcreaterole,
           'replication', r.rolreplication,
           'bypass_rls', r.rolbypassrls,
           'inherit', r.rolinherit,
           'connection_limit', r.rolconnlimit
         )
  FROM pg_catalog.pg_roles AS r

  UNION ALL
  SELECT 'role_membership', parent.rolname || ' -> ' || member.rolname,
         'MEMBERSHIP',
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

  UNION ALL
  SELECT 'default_privilege', n.nspname || '.' || pg_catalog.pg_get_userbyid(d.defaclrole),
         CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
         pg_catalog.jsonb_build_object(
           'object_type', d.defaclobjtype,
           'grantor', grantor.rolname,
           'privilege', acl.privilege_type,
           'grantable', acl.is_grantable
         )
  FROM pg_catalog.pg_default_acl AS d
  JOIN pg_catalog.pg_namespace AS n ON n.oid = d.defaclnamespace
  JOIN target_schemas AS s ON s.schema_name = n.nspname
  CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) AS acl
  LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
  LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor

  UNION ALL
  SELECT 'extension', e.extname, 'INSTALLED',
         pg_catalog.jsonb_build_object(
           'version', e.extversion,
           'schema', n.nspname,
           'owner', pg_catalog.pg_get_userbyid(e.extowner),
           'relocatable', e.extrelocatable
         )
  FROM pg_catalog.pg_extension AS e
  JOIN pg_catalog.pg_namespace AS n ON n.oid = e.extnamespace

  UNION ALL
  SELECT 'extension_requirement', 'btree_gist',
         CASE WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_extension WHERE extname = 'btree_gist')
           THEN 'PRESENT' ELSE 'ABSENT' END,
         pg_catalog.jsonb_build_object('required_by', 'Trainer session exclusion constraint')

  UNION ALL
  SELECT 'nine_section_evidence',
         section_name,
         evidence_state,
         pg_catalog.jsonb_build_object(
           'section', section_name,
           'evidence_type', 'catalog_fingerprint',
           'warning', 'Presence/absence markers are not migration-history or semantic proof'
         )
  FROM (
    VALUES
      ('Phase 2A foundation', CASE WHEN
        pg_catalog.to_regclass('public.profiles') IS NOT NULL
        AND pg_catalog.to_regclass('public.services') IS NOT NULL
        AND pg_catalog.to_regclass('public.appointments') IS NOT NULL
        AND EXISTS (SELECT 1 FROM pg_catalog.pg_constraint WHERE conname = 'appointments_no_overlap')
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Phase 2B booking', CASE WHEN
        EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'booking_api')
        AND EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'booking_executor')
        AND EXISTS (SELECT 1 FROM pg_catalog.pg_proc AS p JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace WHERE n.nspname = 'public' AND p.proname = 'booking_create')
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Barber booking', CASE WHEN
        pg_catalog.to_regclass('public.profiles') IS NOT NULL
        AND pg_catalog.to_regclass('public.services') IS NOT NULL
        AND pg_catalog.to_regclass('public.appointments') IS NOT NULL
        AND EXISTS (SELECT 1 FROM pg_catalog.pg_proc AS p JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace WHERE n.nspname = 'public' AND p.proname = 'booking_create')
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Customer information', CASE WHEN
        EXISTS (SELECT 1 FROM marker_summary WHERE migration_name = '20260930193000_business_customer_information'
          AND present_count = marker_count AND marker_count > 0)
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Public booking policy', CASE WHEN
        EXISTS (SELECT 1 FROM marker_summary WHERE migration_name = '20260930220000_public_booking_policy'
          AND present_count = marker_count AND marker_count > 0)
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Business Type', CASE WHEN
        EXISTS (SELECT 1 FROM marker_summary WHERE migration_name = '20261029120000_business_type'
          AND present_count = marker_count AND marker_count > 0)
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Admin', CASE WHEN
        EXISTS (SELECT 1 FROM marker_summary WHERE migration_name = '20261029160000_platform_admin_mvp'
          AND present_count = marker_count AND marker_count > 0)
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Trainer MVP', CASE WHEN
        EXISTS (SELECT 1 FROM marker_summary WHERE migration_name = '20261030110000_trainer_sessions_mvp'
          AND present_count = marker_count AND marker_count > 0)
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END),
      ('Trainer series listing', CASE WHEN
        EXISTS (SELECT 1 FROM marker_summary WHERE migration_name = '20261030140000_trainer_series_listing'
          AND present_count = marker_count AND marker_count > 0)
        THEN 'ALL_REQUIRED_MARKERS_PRESENT' ELSE 'INCOMPLETE_FINGERPRINT' END)
  ) AS sections(section_name, evidence_state)

  UNION ALL
  SELECT 'migration_history',
         'supabase_migrations.schema_migrations',
         CASE
           WHEN c.oid IS NULL THEN 'RELATION_ABSENT'
           WHEN v.attnum IS NULL THEN 'VERSION_COLUMN_ABSENT'
           ELSE 'RELATION_AND_VERSION_COLUMN_PRESENT'
         END,
         pg_catalog.jsonb_build_object(
           'schema_present', n.oid IS NOT NULL,
           'relation_kind', c.relkind,
           'version_type', CASE WHEN v.attnum IS NOT NULL
             THEN pg_catalog.format_type(v.atttypid, v.atttypmod) END,
           'note', 'This SELECT-only inventory does not read migration-history rows.'
         )
  FROM (SELECT 1) AS singleton
  LEFT JOIN pg_catalog.pg_namespace AS n ON n.nspname = 'supabase_migrations'
  LEFT JOIN pg_catalog.pg_class AS c
    ON c.relnamespace = n.oid AND c.relname = 'schema_migrations'
  LEFT JOIN pg_catalog.pg_attribute AS v
    ON v.attrelid = c.oid AND v.attname = 'version'
   AND v.attnum > 0 AND NOT v.attisdropped

  UNION ALL
  SELECT 'migration_fingerprint', s.migration_name,
         CASE
           WHEN s.present_count = s.marker_count AND s.marker_count > 0
             THEN 'ALL_FINGERPRINT_MARKERS_PRESENT'
           WHEN s.present_count = 0 THEN 'NO_FINGERPRINT_MARKERS_PRESENT'
           ELSE 'PARTIAL_FINGERPRINT'
         END,
         pg_catalog.jsonb_build_object(
           'present_markers', s.present_count,
           'total_markers', s.marker_count,
           'prerequisite_markers_present', s.prerequisite_present_count,
           'prerequisite_marker_count', s.prerequisite_count,
           'warning', 'Fingerprint is not migration history or proof of semantic equivalence.'
         )
  FROM marker_summary AS s

  UNION ALL
  SELECT 'migration_marker', migration_name || ': ' || marker_name,
         CASE WHEN is_present THEN 'PRESENT' ELSE 'ABSENT' END,
         pg_catalog.jsonb_build_object('is_prerequisite', is_prerequisite)
  FROM release_markers
)
SELECT section, object_name, evidence_state, details
FROM inventory
ORDER BY section, object_name, evidence_state;
