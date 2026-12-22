-- Operator-executed Production/Staging metadata gap collection.
-- SELECT/Catalog metadata only. No table rows, migration-history rows,
-- customer/appointment records, application-row reads, DDL, or privilege changes.
-- Run only after explicit target and audit-window approval.

WITH target_schemas(schema_name) AS (
  VALUES ('public'::name), ('phase2_private'::name)
),
required_objects(section_name, object_name, object_schema, parent_relation) AS (
  VALUES
    ('constraint','profiles_business_type_check','public','public.profiles'),
    ('constraint','profiles_business_status_check','public','public.profiles'),
    ('constraint','profiles_cancellation_notice_hours_check','public','public.profiles'),
    ('constraint','appointments_no_overlap','public','public.appointments'),
    ('constraint','trainer_sessions_no_overlap','public','public.trainer_sessions'),
    ('trigger','phase2b_pilot_write_gate_appointments','public','public.appointments'),
    ('trigger','appointments_business_type_booking_guard','public','public.appointments'),
    ('trigger','appointments_business_status_booking_guard','public','public.appointments'),
    ('trigger','trainer_sessions_capacity_guard','public','public.trainer_sessions'),
    ('trigger','trainer_registrations_capacity_guard','public','public.trainer_registrations'),
    ('function','public_booking_catalog','public',NULL),
    ('function','public_available_slots','public',NULL),
    ('function','booking_create','public',NULL),
    ('function','owner_create_appointment','public',NULL),
    ('function','public_business_type','public',NULL),
    ('function','platform_admin_check','public',NULL),
    ('function','platform_admin_create_business','public',NULL),
    ('function','platform_admin_set_business_status','public',NULL),
    ('function','trainer_book_session','public',NULL),
    ('function','trainer_owner_list_series','public',NULL),
    ('function','current_auth_uid','phase2_private',NULL),
    ('relation','profiles','public',NULL),
    ('relation','services','public',NULL),
    ('relation','appointments','public',NULL),
    ('relation','customers','public',NULL),
    ('relation','trainer_series','public',NULL),
    ('relation','trainer_sessions','public',NULL),
    ('relation','trainer_registrations','public',NULL),
    ('relation','platform_admins','phase2_private',NULL),
    ('relation','trainer_registration_tokens','phase2_private',NULL)
)
SELECT 'target'::text AS section,
       current_database()::text AS object_name,
       'INSPECT_APPROVED_TARGET'::text AS evidence_state,
       pg_catalog.jsonb_build_object(
         'database', current_database(),
         'current_role', current_user,
         'session_role', session_user,
         'server_version', pg_catalog.current_setting('server_version'),
         'server_version_num', pg_catalog.current_setting('server_version_num'),
         'current_user_is_superuser', r.rolsuper,
         'bypasses_rls', r.rolbypassrls,
         'transaction_read_only', pg_catalog.current_setting('transaction_read_only')
       ) AS details
FROM pg_catalog.pg_roles AS r
WHERE r.rolname = current_user

UNION ALL
SELECT 'role', required_role.role_name,
       CASE WHEN r.oid IS NULL THEN 'ABSENT' ELSE 'PRESENT' END,
       pg_catalog.jsonb_build_object(
         'login', r.rolcanlogin,
         'superuser', r.rolsuper,
         'bypass_rls', r.rolbypassrls,
         'inherit', r.rolinherit,
         'create_role', r.rolcreaterole,
         'create_database', r.rolcreatedb,
         'public_schema_create', CASE WHEN r.oid IS NULL THEN NULL
           ELSE pg_catalog.has_schema_privilege(r.oid, 'public', 'CREATE') END,
         'phase2_private_schema_create', CASE WHEN r.oid IS NULL OR pg_catalog.to_regnamespace('phase2_private') IS NULL THEN NULL
           ELSE pg_catalog.has_schema_privilege(r.oid, 'phase2_private', 'CREATE') END
       )
FROM (VALUES
  ('postgres'), ('supabase_admin'), ('anon'), ('authenticated'),
  ('service_role'), ('booking_api'), ('booking_executor')
) AS required_role(role_name)
LEFT JOIN pg_catalog.pg_roles AS r ON r.rolname = required_role.role_name

UNION ALL
SELECT 'role_membership', parent.rolname || ' -> ' || member.rolname,
       'PRESENT', pg_catalog.jsonb_build_object(
         'grantor', grantor.rolname,
         'admin_option', m.admin_option,
         'inherit_option', m.inherit_option,
         'set_option', m.set_option
       )
FROM pg_catalog.pg_auth_members AS m
JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
WHERE parent.rolname IN ('booking_api','booking_executor','postgres','supabase_admin')
   OR member.rolname IN ('booking_api','booking_executor','postgres','supabase_admin')

UNION ALL
SELECT 'object_dependency', ro.object_name,
       CASE
         WHEN ro.section_name = 'relation' THEN
           CASE WHEN pg_catalog.to_regclass(ro.object_schema || '.' || ro.object_name) IS NOT NULL
             THEN 'PRESENT' ELSE 'ABSENT' END
         WHEN ro.section_name = 'constraint' THEN
           CASE WHEN EXISTS (
             SELECT 1 FROM pg_catalog.pg_constraint AS con
             JOIN pg_catalog.pg_class AS parent ON parent.oid = con.conrelid
             JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = parent.relnamespace
             WHERE con.conname = ro.object_name
               AND con.convalidated
               AND namespace.nspname = ro.object_schema
               AND pg_catalog.to_regclass(ro.parent_relation) = parent.oid
           ) THEN 'VALIDATED_PRESENT' ELSE 'ABSENT_OR_NOT_VALIDATED' END
         WHEN ro.section_name = 'trigger' THEN
           CASE WHEN EXISTS (
             SELECT 1 FROM pg_catalog.pg_trigger AS trigger
             JOIN pg_catalog.pg_class AS parent ON parent.oid = trigger.tgrelid
             JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = parent.relnamespace
             WHERE trigger.tgname = ro.object_name
               AND NOT trigger.tgisinternal
               AND trigger.tgenabled = 'O'
               AND namespace.nspname = ro.object_schema
               AND pg_catalog.to_regclass(ro.parent_relation) = parent.oid
           ) THEN 'ENABLED_PRESENT' ELSE 'ABSENT_OR_DISABLED' END
         WHEN ro.section_name = 'function' THEN
           CASE WHEN EXISTS (
             SELECT 1 FROM pg_catalog.pg_proc AS proc
             JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = proc.pronamespace
             WHERE proc.proname = ro.object_name
               AND namespace.nspname = ro.object_schema
           ) THEN 'PRESENT' ELSE 'ABSENT' END
       END,
       pg_catalog.jsonb_build_object(
         'kind', ro.section_name,
         'object_name', ro.object_name,
         'schema', ro.object_schema,
         'parent_relation', ro.parent_relation
       )
FROM required_objects AS ro

UNION ALL
SELECT 'public_booking_preflight', 'public.public_booking_catalog(text)',
       CASE WHEN function.oid IS NULL THEN 'ABSENT' ELSE 'PRESENT' END,
       pg_catalog.jsonb_build_object(
         'result_signature', CASE WHEN function.oid IS NULL THEN NULL
           ELSE pg_catalog.pg_get_function_result(function.oid) END,
         'owner', CASE WHEN function.oid IS NULL THEN NULL
           ELSE pg_catalog.pg_get_userbyid(function.proowner) END,
         'security_definer', CASE WHEN function.oid IS NULL THEN NULL ELSE function.prosecdef END,
         'configuration', CASE WHEN function.oid IS NULL THEN NULL ELSE function.proconfig END,
         'effective_execute', pg_catalog.jsonb_build_object(
           'anon', CASE WHEN pg_catalog.to_regrole('anon') IS NULL OR function.oid IS NULL THEN NULL
             ELSE pg_catalog.has_function_privilege('anon', function.oid, 'EXECUTE') END,
           'authenticated', CASE WHEN pg_catalog.to_regrole('authenticated') IS NULL OR function.oid IS NULL THEN NULL
             ELSE pg_catalog.has_function_privilege('authenticated', function.oid, 'EXECUTE') END,
           'booking_api', CASE WHEN pg_catalog.to_regrole('booking_api') IS NULL OR function.oid IS NULL THEN NULL
             ELSE pg_catalog.has_function_privilege('booking_api', function.oid, 'EXECUTE') END
         ),
         'dependency_count', CASE WHEN function.oid IS NULL THEN 0 ELSE (
           SELECT pg_catalog.count(*) FROM pg_catalog.pg_depend AS dependency
           WHERE dependency.refclassid = 'pg_catalog.pg_proc'::regclass
             AND dependency.refobjid = function.oid
             AND dependency.deptype <> 'i'
         ) END
       )
FROM (SELECT pg_catalog.to_regprocedure('public.public_booking_catalog(text)') AS oid) AS target
LEFT JOIN pg_catalog.pg_proc AS function ON function.oid = target.oid

UNION ALL
SELECT 'source_column', 'public.profiles.cancellation_notice_hours',
       CASE WHEN source_attr.attnum IS NULL THEN 'ABSENT' ELSE 'PRESENT' END,
       pg_catalog.jsonb_build_object(
         'type', CASE WHEN source_attr.attnum IS NULL THEN NULL
           ELSE pg_catalog.format_type(source_attr.atttypid, source_attr.atttypmod) END,
         'not_null', source_attr.attnotnull,
         'default', CASE WHEN source_default.adbin IS NULL THEN NULL
           ELSE pg_catalog.pg_get_expr(source_default.adbin, source_default.adrelid) END,
         'booking_executor_can_select', CASE
           WHEN pg_catalog.to_regrole('booking_executor') IS NULL OR source_attr.attnum IS NULL THEN NULL
           ELSE pg_catalog.has_column_privilege('booking_executor', 'public.profiles', 'cancellation_notice_hours', 'SELECT') END
       )
FROM (SELECT 1) AS singleton
LEFT JOIN pg_catalog.pg_attribute AS source_attr
  ON source_attr.attrelid = pg_catalog.to_regclass('public.profiles')
 AND source_attr.attname = 'cancellation_notice_hours'
 AND source_attr.attnum > 0 AND NOT source_attr.attisdropped
LEFT JOIN pg_catalog.pg_attrdef AS source_default
  ON source_default.adrelid = source_attr.attrelid AND source_default.adnum = source_attr.attnum

UNION ALL
SELECT 'extension', required_extension.extension_name,
       CASE WHEN extension.oid IS NULL THEN 'ABSENT' ELSE 'INSTALLED' END,
       pg_catalog.jsonb_build_object(
         'version', extension.extversion,
         'schema', namespace.nspname,
         'owner', CASE WHEN extension.oid IS NULL THEN NULL
           ELSE pg_catalog.pg_get_userbyid(extension.extowner) END
       )
FROM (VALUES ('btree_gist'), ('pgcrypto'), ('uuid-ossp'))
  AS required_extension(extension_name)
LEFT JOIN pg_catalog.pg_extension AS extension ON extension.extname = required_extension.extension_name
LEFT JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = extension.extnamespace

UNION ALL
SELECT 'migration_history_catalog', 'supabase_migrations.schema_migrations',
       CASE WHEN relation.oid IS NULL THEN 'RELATION_ABSENT'
            WHEN version.attnum IS NULL THEN 'VERSION_COLUMN_ABSENT'
            ELSE 'RELATION_AND_VERSION_COLUMN_PRESENT' END,
       pg_catalog.jsonb_build_object(
         'relation_kind', relation.relkind,
         'version_type', CASE WHEN version.attnum IS NULL THEN NULL
           ELSE pg_catalog.format_type(version.atttypid, version.atttypmod) END,
         'history_rows_read', false
       )
FROM (SELECT 1) AS singleton
LEFT JOIN pg_catalog.pg_namespace AS namespace ON namespace.nspname = 'supabase_migrations'
LEFT JOIN pg_catalog.pg_class AS relation ON relation.relnamespace = namespace.oid
 AND relation.relname = 'schema_migrations'
LEFT JOIN pg_catalog.pg_attribute AS version ON version.attrelid = relation.oid
 AND version.attname = 'version' AND version.attnum > 0 AND NOT version.attisdropped

ORDER BY 1,2,3;
