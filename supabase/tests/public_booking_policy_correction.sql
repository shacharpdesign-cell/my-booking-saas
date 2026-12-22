DO $test$
DECLARE
  v_oid oid := 'public.public_booking_catalog(text)'::regprocedure;
BEGIN
  IF pg_catalog.pg_get_function_result(v_oid)
       <> 'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text, cancellation_notice_hours integer)'
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc AS p
       WHERE p.oid = v_oid
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     )
     OR NOT pg_catalog.has_function_privilege('anon', v_oid, 'EXECUTE')
     OR NOT pg_catalog.has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('booking_api', v_oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', v_oid, 'EXECUTE')
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.aclexplode(
         COALESCE(
           (SELECT p.proacl FROM pg_catalog.pg_proc AS p WHERE p.oid = v_oid),
           pg_catalog.acldefault(
             'f',
             (SELECT p.proowner FROM pg_catalog.pg_proc AS p WHERE p.oid = v_oid)
           )
         )
       ) AS acl
       WHERE acl.grantee = 0
          OR acl.grantee = 'booking_api'::regrole
          OR acl.grantee = 'service_role'::regrole
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_auth_members AS m
       JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
       JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
       JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
       WHERE parent.rolname = 'booking_executor'
         AND member.rolname = 'postgres'
         AND grantor.rolname = 'postgres'
     )
     OR pg_catalog.has_schema_privilege('booking_executor', 'public', 'CREATE') THEN
    RAISE EXCEPTION 'Hosted-grant correction did not preserve the catalog contract or remove excess grants';
  END IF;
END;
$test$;
SELECT 'PASS: public catalog exposes cancellation policy only to anon/authenticated and retains restricted ownership' AS result;
