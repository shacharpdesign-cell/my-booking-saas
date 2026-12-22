BEGIN;

DO $executor_membership_regression$
BEGIN
  IF EXISTS (
       SELECT 1
       FROM pg_catalog.pg_auth_members AS membership
       JOIN pg_catalog.pg_roles AS granted_role ON granted_role.oid = membership.roleid
       JOIN pg_catalog.pg_roles AS member_role ON member_role.oid = membership.member
       JOIN pg_catalog.pg_roles AS grantor_role ON grantor_role.oid = membership.grantor
       WHERE granted_role.rolname = 'booking_executor'
         AND NOT (member_role.rolname = 'postgres'
           AND grantor_role.rolname = 'supabase_admin'
           AND NOT membership.inherit_option
           AND NOT membership.set_option
           AND membership.admin_option)
     ) OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR has_schema_privilege('booking_executor', 'phase2_private', 'CREATE')
     THEN
    RAISE EXCEPTION 'Business type regression failed: unexpected booking_executor creator membership or schema CREATE privilege';
  END IF;
END;
$executor_membership_regression$;

INSERT INTO auth.users(id, aud, role) VALUES
 ('7f000000-0000-4000-8000-000000000101','authenticated','authenticated'),
 ('7f000000-0000-4000-8000-000000000102','authenticated','authenticated'),
 ('7f000000-0000-4000-8000-000000000103','authenticated','authenticated'),
 ('7f000000-0000-4000-8000-000000000104','authenticated','authenticated'),
 ('7f000000-0000-4000-8000-000000000105','authenticated','authenticated');

INSERT INTO public.profiles(id, business_name, slug, weekly_hours) VALUES
 ('7f000000-0000-4000-8000-000000000101','Module barber test','module-barber-test',
  '{"0":{"is_open":true,"start":"08:00","end":"18:00"},"1":{"is_open":true,"start":"08:00","end":"18:00"},"2":{"is_open":true,"start":"08:00","end":"18:00"},"3":{"is_open":true,"start":"08:00","end":"18:00"},"4":{"is_open":true,"start":"08:00","end":"18:00"},"5":{"is_open":true,"start":"08:00","end":"18:00"},"6":{"is_open":true,"start":"08:00","end":"18:00"}}'),
 ('7f000000-0000-4000-8000-000000000102','Module trainer test','module-trainer-test',
  '{"0":{"is_open":true,"start":"08:00","end":"18:00"},"1":{"is_open":true,"start":"08:00","end":"18:00"},"2":{"is_open":true,"start":"08:00","end":"18:00"},"3":{"is_open":true,"start":"08:00","end":"18:00"},"4":{"is_open":true,"start":"08:00","end":"18:00"},"5":{"is_open":true,"start":"08:00","end":"18:00"},"6":{"is_open":true,"start":"08:00","end":"18:00"}}'),
 ('7f000000-0000-4000-8000-000000000103','Legacy type test','module-legacy-type-test','{}');

INSERT INTO public.profiles(id, business_name, slug, weekly_hours)
VALUES ('7f000000-0000-4000-8000-000000000104','Default type test','module-default-type-test','{}');

INSERT INTO public.services(id, profile_id, name, duration_minutes, price, is_active) VALUES
 ('7f000000-0000-4000-8000-000000000201','7f000000-0000-4000-8000-000000000101','Barber service',30,100,true),
 ('7f000000-0000-4000-8000-000000000202','7f000000-0000-4000-8000-000000000102','Trainer service',45,150,true),
 ('7f000000-0000-4000-8000-000000000203','7f000000-0000-4000-8000-000000000104','Default barber service',30,100,true);

DO $test$
DECLARE
  actual_type text;
  result_code text;
BEGIN
  IF NOT has_column_privilege('authenticated', 'public.profiles', 'business_type', 'INSERT')
     OR has_column_privilege('authenticated', 'public.profiles', 'business_type', 'UPDATE') THEN
    RAISE EXCEPTION 'Business type signup column grant is missing or permits owner changes';
  END IF;

  UPDATE phase2_private.pilot_control SET writes_enabled = true WHERE singleton;
  UPDATE public.profiles
  SET business_type = 'trainer'
  WHERE id = '7f000000-0000-4000-8000-000000000102';

  IF NOT has_function_privilege('anon', 'public.public_business_type(text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.public_business_type(text)', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.public_business_type(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Public business type RPC grants are broader or narrower than expected';
  END IF;
  IF has_function_privilege('authenticator', 'public.public_business_type(text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.public_business_type(text)', 'EXECUTE')
     OR has_function_privilege('anon', 'phase2_private.guard_business_type_appointment_write()', 'EXECUTE')
     OR has_function_privilege('authenticated', 'phase2_private.guard_business_type_appointment_write()', 'EXECUTE')
     OR has_function_privilege('booking_api', 'phase2_private.guard_business_type_appointment_write()', 'EXECUTE')
     OR has_function_privilege('service_role', 'phase2_private.guard_business_type_appointment_write()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Business type module or trigger RPC is exposed to an unintended role';
  END IF;
  IF NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'public.public_business_type(text)'::regprocedure
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       WHERE p.oid = 'phase2_private.guard_business_type_appointment_write()'::regprocedure
         AND p.proowner = 'booking_executor'::regrole
         AND p.prosecdef
         AND p.proconfig @> ARRAY['search_path=pg_catalog']
     ) THEN
    RAISE EXCEPTION 'Business type functions have unexpected owners or security settings';
  END IF;

  SELECT business_type INTO STRICT actual_type
  FROM public.profiles
  WHERE id = '7f000000-0000-4000-8000-000000000104';
  IF actual_type <> 'barber' THEN
    RAISE EXCEPTION 'Existing client insert did not retain barber default';
  END IF;

  SELECT public.booking_create(
    'module-barber-test',
    '7f000000-0000-4000-8000-000000000201',
    CURRENT_DATE + 1,
    TIME '10:00',
    'Synthetic barber customer',
    '+972501234567',
    repeat('c', 64)
  ) INTO result_code;
  IF result_code <> 'BOOKED' THEN
    RAISE EXCEPTION 'Existing public barber booking changed after type migration; result=%', result_code;
  END IF;

  PERFORM set_config(
    'request.jwt.claim.sub',
    '7f000000-0000-4000-8000-000000000101',
    true
  );
  SELECT public.owner_create_appointment(
    '7f000000-0000-4000-8000-000000000201',
    CURRENT_DATE + 1,
    TIME '11:00',
    'Synthetic barber customer',
    '+972501234567',
    repeat('d', 64)
  ) INTO result_code;
  IF result_code <> 'BOOKED' THEN
    RAISE EXCEPTION 'Existing owner barber booking changed after type migration; result=%', result_code;
  END IF;

  BEGIN
    INSERT INTO public.profiles(id, business_name, slug, weekly_hours, business_type)
    VALUES ('7f000000-0000-4000-8000-000000000105','Invalid type test','module-invalid-type-test','{}','gym');
    RAISE EXCEPTION 'Unsupported business type was accepted';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  SELECT public.public_business_type('module-trainer-test') INTO STRICT actual_type;
  IF actual_type <> 'trainer' THEN
    RAISE EXCEPTION 'Public type RPC did not return trainer module type';
  END IF;

  SELECT public.public_business_type('module-barber-test') INTO STRICT actual_type;
  IF actual_type <> 'barber' THEN
    RAISE EXCEPTION 'Public type RPC changed the existing barber module type';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.public_booking_catalog('module-barber-test') AS catalog
    WHERE catalog.service_id = '7f000000-0000-4000-8000-000000000201'
      AND catalog.service_name = 'Barber service'
  ) THEN
    RAISE EXCEPTION 'Existing barber catalog result changed after business type migration';
  END IF;

  IF (SELECT result_shape FROM phase2_test.business_type_catalog_before_shape)
       IS DISTINCT FROM pg_get_function_result('public.public_booking_catalog(text)'::regprocedure)
     OR (SELECT result_shape FROM phase2_test.business_type_catalog_before_shape)
       IS DISTINCT FROM 'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text, cancellation_notice_hours integer)' THEN
    RAISE EXCEPTION 'Barber catalog result shape changed across business type migration';
  END IF;
  IF EXISTS (
       SELECT * FROM phase2_test.business_type_catalog_before
       EXCEPT ALL
       SELECT * FROM public.public_booking_catalog('fixture-business-a')
     ) OR EXISTS (
       SELECT * FROM public.public_booking_catalog('fixture-business-a')
       EXCEPT ALL
       SELECT * FROM phase2_test.business_type_catalog_before
     ) THEN
    RAISE EXCEPTION 'Barber catalog data changed across business type migration';
  END IF;

  SELECT public.booking_create(
    'module-trainer-test',
    '7f000000-0000-4000-8000-000000000202',
    CURRENT_DATE + 1,
    TIME '12:00',
    'Synthetic trainer customer',
    '+972501234567',
    repeat('a', 64)
  ) INTO result_code;
  IF result_code <> 'INTERNAL_ERROR' THEN
    RAISE EXCEPTION 'Public booking did not reject trainer type; result=%', result_code;
  END IF;

  PERFORM set_config(
    'request.jwt.claim.sub',
    '7f000000-0000-4000-8000-000000000102',
    true
  );
  SELECT public.owner_create_appointment(
    '7f000000-0000-4000-8000-000000000202',
    CURRENT_DATE + 1,
    TIME '13:00',
    'Synthetic trainer customer',
    '+972501234567',
    repeat('b', 64)
  ) INTO result_code;
  IF result_code <> 'INTERNAL_ERROR' THEN
    RAISE EXCEPTION 'Owner booking did not reject trainer type; result=%', result_code;
  END IF;

  BEGIN
    UPDATE public.appointments
    SET profile_id = '7f000000-0000-4000-8000-000000000102'
    WHERE profile_id = '7f000000-0000-4000-8000-000000000101';
    RAISE EXCEPTION 'Appointment reschedule/reassignment bypassed the trainer guard';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  IF EXISTS (
    SELECT 1 FROM public.appointments
    WHERE profile_id = '7f000000-0000-4000-8000-000000000102'
  ) THEN
    RAISE EXCEPTION 'Trainer booking trigger allowed an appointment to be inserted';
  END IF;
END;
$test$;

ROLLBACK;
SELECT 'PASS: barber default and booking compatibility, constrained types, type lookup, and trainer booking rejection; transaction rolled back' AS result;