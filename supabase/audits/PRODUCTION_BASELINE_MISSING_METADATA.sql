-- DEPRECATED: broad gap collector retained for review compatibility.
-- The approved final file is FINAL_PRODUCTION_METADATA_COLLECTION.sql.
-- Read-only Production/Staging baseline gap collector.
-- SELECT/Catalog metadata only. Never reads table rows, Auth/Storage data,
-- migration history rows, or application/customer/appointment rows.
-- Run only after separate operator approval naming the exact target.

WITH target_schemas(schema_name) AS (
  VALUES ('public'::name), ('phase2_private'::name), ('auth'::name)
)
SELECT 'target' AS section, current_database() AS object_name,
       'INSPECT_APPROVED_TARGET' AS evidence_state,
       pg_catalog.jsonb_build_object(
         'database', current_database(),
         'current_role', current_user,
         'session_role', session_user,
         'server_version', pg_catalog.current_setting('server_version'),
         'server_version_num', pg_catalog.current_setting('server_version_num'),
         'current_user_is_superuser', r.rolsuper,
         'bypasses_rls', r.rolbypassrls
       ) AS details
FROM pg_catalog.pg_roles AS r
WHERE r.rolname = current_user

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
SELECT 'role', r.rolname, 'PRESENT', pg_catalog.jsonb_build_object(
  'login', r.rolcanlogin, 'superuser', r.rolsuper,
  'bypass_rls', r.rolbypassrls, 'inherit', r.rolinherit,
  'create_role', r.rolcreaterole, 'create_database', r.rolcreatedb,
  'public_schema_create', pg_catalog.has_schema_privilege(r.oid, 'public', 'CREATE'),
  'phase2_private_schema_create', CASE WHEN pg_catalog.to_regnamespace('phase2_private') IS NULL
    THEN NULL ELSE pg_catalog.has_schema_privilege(r.oid, 'phase2_private', 'CREATE') END
)
FROM pg_catalog.pg_roles AS r
WHERE r.rolname IN ('postgres','supabase_admin','anon','authenticated','service_role','booking_api','booking_executor')

UNION ALL
SELECT 'relation', n.nspname || '.' || c.relname,
       CASE WHEN c.relrowsecurity THEN 'RLS_ENABLED' ELSE 'RLS_DISABLED' END,
       pg_catalog.jsonb_build_object(
         'kind', c.relkind, 'owner', pg_catalog.pg_get_userbyid(c.relowner),
         'forcerowsecurity', c.relforcerowsecurity,
         'view_definition', CASE WHEN c.relkind IN ('v','m') THEN pg_catalog.pg_get_viewdef(c.oid, true) END
       )
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
JOIN target_schemas AS s ON s.schema_name = n.nspname
WHERE c.relkind IN ('r','p','v','m','S')

UNION ALL
SELECT 'column', n.nspname || '.' || c.relname || '.' || a.attname, 'DEFINITION',
       pg_catalog.jsonb_build_object(
         'position', a.attnum, 'type', pg_catalog.format_type(a.atttypid, a.atttypmod),
         'not_null', a.attnotnull, 'default', pg_catalog.pg_get_expr(d.adbin, d.adrelid, true),
         'identity', a.attidentity, 'generated', a.attgenerated
       )
FROM pg_catalog.pg_attribute AS a
JOIN pg_catalog.pg_class AS c ON c.oid = a.attrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
JOIN target_schemas AS s ON s.schema_name = n.nspname
LEFT JOIN pg_catalog.pg_attrdef AS d ON d.adrelid = c.oid AND d.adnum = a.attnum
WHERE a.attnum > 0 AND NOT a.attisdropped AND c.relkind IN ('r','p','v','m','S')

UNION ALL
SELECT 'constraint', n.nspname || '.' || c.relname || '.' || con.conname,
       CASE WHEN con.convalidated THEN 'VALIDATED' ELSE 'NOT_VALIDATED' END,
       pg_catalog.jsonb_build_object(
         'type', con.contype, 'definition', pg_catalog.pg_get_constraintdef(con.oid, true),
         'deferrable', con.condeferrable, 'initially_deferred', con.condeferred
       )
FROM pg_catalog.pg_constraint AS con
JOIN pg_catalog.pg_class AS c ON c.oid = con.conrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
JOIN target_schemas AS s ON s.schema_name = n.nspname

UNION ALL
SELECT 'index', n.nspname || '.' || table_class.relname || '.' || index_class.relname,
       CASE WHEN idx.indisvalid THEN 'VALID' ELSE 'INVALID' END,
       pg_catalog.jsonb_build_object(
         'definition', pg_catalog.pg_get_indexdef(index_class.oid),
         'primary', idx.indisprimary, 'unique', idx.indisunique,
         'valid', idx.indisvalid
       )
FROM pg_catalog.pg_index AS idx
JOIN pg_catalog.pg_class AS table_class ON table_class.oid = idx.indrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = table_class.relnamespace
JOIN pg_catalog.pg_class AS index_class ON index_class.oid = idx.indexrelid
JOIN target_schemas AS s ON s.schema_name = n.nspname

UNION ALL
SELECT 'rls_policy', n.nspname || '.' || c.relname || '.' || p.polname,
       p.polcmd::text,
       pg_catalog.jsonb_build_object(
         'roles', p.polroles, 'permissive', p.polpermissive,
         'using', pg_catalog.pg_get_expr(p.polqual, p.polrelid, true),
         'with_check', pg_catalog.pg_get_expr(p.polwithcheck, p.polrelid, true)
       )
FROM pg_catalog.pg_policy AS p
JOIN pg_catalog.pg_class AS c ON c.oid = p.polrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
JOIN target_schemas AS s ON s.schema_name = n.nspname

UNION ALL
SELECT 'trigger', n.nspname || '.' || c.relname || '.' || t.tgname,
       CASE WHEN t.tgenabled = 'O' THEN 'ENABLED' ELSE 'DISABLED' END,
       pg_catalog.jsonb_build_object(
         'definition', pg_catalog.pg_get_triggerdef(t.oid, true),
         'function', pg_catalog.pg_get_userbyid(fn.proowner)
       )
FROM pg_catalog.pg_trigger AS t
JOIN pg_catalog.pg_class AS c ON c.oid = t.tgrelid
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
JOIN pg_catalog.pg_proc AS fn ON fn.oid = t.tgfoid
JOIN target_schemas AS s ON s.schema_name = n.nspname
WHERE NOT t.tgisinternal

UNION ALL
SELECT 'function', n.nspname || '.' || p.proname,
       'PRESENT', pg_catalog.jsonb_build_object(
         'identity_arguments', pg_catalog.pg_get_function_identity_arguments(p.oid),
         'result', pg_catalog.pg_get_function_result(p.oid),
         'owner', pg_catalog.pg_get_userbyid(p.proowner),
         'security_definer', p.prosecdef,
         'configuration', p.proconfig,
         'definition', pg_catalog.pg_get_functiondef(p.oid)
       )
FROM pg_catalog.pg_proc AS p
JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
JOIN target_schemas AS s ON s.schema_name = n.nspname
WHERE p.proname IN (
  'public_booking_catalog','consume_booking_rate_limit','booking_create','owner_create_appointment','owner_transition_appointment','owner_reschedule_appointment','customer_appointment_management','customer_cancel_appointment',
  'public_available_slots','public_business_type','platform_admin_check','platform_admin_list_businesses','platform_admin_create_business','platform_admin_set_business_status','public_business_is_active',
  'trainer_public_sessions','trainer_book_session','trainer_cancel_registration','trainer_owner_create_session','trainer_owner_list_sessions','trainer_owner_list_registrations','trainer_owner_create_series','trainer_owner_extend_series','trainer_owner_cancel_series','trainer_owner_cancel_session','trainer_owner_set_capacity','trainer_owner_reschedule_session','trainer_owner_complete_session','trainer_owner_set_registration_status','trainer_owner_list_series'
)

UNION ALL
SELECT 'acl_relation', n.nspname || '.' || c.relname,
       CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
       pg_catalog.jsonb_build_object('grantor', grantor.rolname,'privilege',acl.privilege_type,'grantable',acl.is_grantable)
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(c.relacl, pg_catalog.acldefault('r', c.relowner))) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
JOIN target_schemas AS s ON s.schema_name = n.nspname

UNION ALL
SELECT 'acl_function', n.nspname || '.' || p.proname,
       CASE WHEN acl.grantee = 0 THEN 'PUBLIC' ELSE grantee.rolname END,
       pg_catalog.jsonb_build_object('identity_arguments', pg_catalog.pg_get_function_identity_arguments(p.oid),'grantor',grantor.rolname,'privilege',acl.privilege_type,'grantable',acl.is_grantable)
FROM pg_catalog.pg_proc AS p
JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) AS acl
LEFT JOIN pg_catalog.pg_roles AS grantee ON grantee.oid = acl.grantee
LEFT JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = acl.grantor
JOIN target_schemas AS s ON s.schema_name = n.nspname

UNION ALL
SELECT 'extension', e.extname, 'INSTALLED',
       pg_catalog.jsonb_build_object('version',e.extversion,'schema',n.nspname,'owner',pg_catalog.pg_get_userbyid(e.extowner))
FROM pg_catalog.pg_extension AS e
JOIN pg_catalog.pg_namespace AS n ON n.oid = e.extnamespace
WHERE e.extname IN ('btree_gist','pgcrypto','uuid-ossp')

UNION ALL
SELECT 'migration_history_catalog', 'supabase_migrations.schema_migrations',
       CASE WHEN c.oid IS NULL THEN 'RELATION_ABSENT'
            WHEN v.attnum IS NULL THEN 'VERSION_COLUMN_ABSENT'
            ELSE 'RELATION_AND_VERSION_COLUMN_PRESENT' END,
       pg_catalog.jsonb_build_object(
         'relation_kind', c.relkind,
         'version_type', CASE WHEN v.attnum IS NOT NULL THEN pg_catalog.format_type(v.atttypid,v.atttypmod) END,
         'history_rows_read', false
       )
FROM (SELECT 1) AS one
LEFT JOIN pg_catalog.pg_namespace AS n ON n.nspname='supabase_migrations'
LEFT JOIN pg_catalog.pg_class AS c ON c.relnamespace=n.oid AND c.relname='schema_migrations'
LEFT JOIN pg_catalog.pg_attribute AS v ON v.attrelid=c.oid AND v.attname='version' AND v.attnum>0 AND NOT v.attisdropped

ORDER BY 1,2,3;
