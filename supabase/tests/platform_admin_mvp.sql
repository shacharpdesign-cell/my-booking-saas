BEGIN;

INSERT INTO auth.users(id, aud, role) VALUES
 ('8f000000-0000-4000-8000-000000000201','authenticated','authenticated'),
 ('8f000000-0000-4000-8000-000000000202','authenticated','authenticated'),
 ('8f000000-0000-4000-8000-000000000203','authenticated','authenticated'),
 ('8f000000-0000-4000-8000-000000000204','authenticated','authenticated'),
 ('8f000000-0000-4000-8000-000000000205','authenticated','authenticated');

INSERT INTO phase2_private.platform_admins(user_id)
VALUES ('8f000000-0000-4000-8000-000000000201');

UPDATE phase2_private.pilot_control SET writes_enabled = true WHERE singleton;

DO $private_admin_acl_assertion$
BEGIN
  IF has_schema_privilege('authenticated', 'phase2_private', 'USAGE')
     OR has_table_privilege('authenticated', 'phase2_private.platform_admins'::regclass,
          'SELECT,INSERT,UPDATE,DELETE')
     OR has_table_privilege('authenticated', 'phase2_private.platform_admin_audit_log'::regclass,
          'SELECT,INSERT,UPDATE,DELETE') THEN
    RAISE EXCEPTION 'Authenticated can access the private platform-admin schema or tables';
  END IF;
END;
$private_admin_acl_assertion$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','8f000000-0000-4000-8000-000000000201',true);

DO $admin_test$
DECLARE
  trainer_id uuid;
  barber_id uuid;
  status_result boolean;
  active_result boolean;
BEGIN
  IF public.platform_admin_check() IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Platform admin grant was not recognized';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.platform_admin_list_businesses(200, 0)
    WHERE id IN (
      'a0000000-0000-4000-8000-000000000001',
      'a0000000-0000-4000-8000-000000000002'
    ) AND business_status <> 'active'
  ) THEN
    RAISE EXCEPTION 'Existing synthetic businesses were not backfilled active';
  END IF;

  trainer_id := public.platform_admin_create_business(
    '8f000000-0000-4000-8000-000000000203',
    'Synthetic Trainer Business',
    'synthetic-trainer-admin-test',
    'trainer'
  );
  barber_id := public.platform_admin_create_business(
    '8f000000-0000-4000-8000-000000000204',
    'Synthetic Barber Business',
    'synthetic-barber-admin-test',
    'barber'
  );

  IF public.platform_admin_create_business(
       '8f000000-0000-4000-8000-000000000203',
       'Synthetic Trainer Business',
       'synthetic-trainer-admin-test',
       'trainer'
     ) IS DISTINCT FROM trainer_id THEN
    RAISE EXCEPTION 'Identical business creation retry was not idempotent';
  END IF;
  BEGIN
    PERFORM public.platform_admin_create_business(
      '8f000000-0000-4000-8000-000000000202',
      'Conflicting Trainer Business',
      'synthetic-trainer-admin-test',
      'trainer'
    );
    RAISE EXCEPTION 'Duplicate business slug was accepted for another owner';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  IF (SELECT business_type FROM public.platform_admin_list_businesses(200, 0)
      WHERE id = trainer_id) <> 'trainer'
     OR (SELECT business_type FROM public.platform_admin_list_businesses(200, 0)
         WHERE id = barber_id) <> 'barber' THEN
    RAISE EXCEPTION 'Admin business creation did not preserve the requested module assignment';
  END IF;

  IF (SELECT business_status FROM public.platform_admin_list_businesses(200, 0)
      WHERE id = trainer_id) <> 'suspended' THEN
    RAISE EXCEPTION 'New business was not created suspended';
  END IF;
  IF public.public_business_is_active('synthetic-trainer-admin-test') IS DISTINCT FROM false
     OR public.public_business_is_active('synthetic-barber-admin-test') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Suspended business was reported active';
  END IF;

  status_result := public.platform_admin_set_business_status(barber_id, 'active');
  IF status_result IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Admin activation RPC returned %, expected true', status_result;
  END IF;
  active_result := public.public_business_is_active('synthetic-barber-admin-test');
  IF active_result IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Business active lookup returned %, expected true after activation', active_result;
  END IF;

  status_result := public.platform_admin_set_business_status(barber_id, 'suspended');
  IF status_result IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Admin suspension RPC returned %, expected true', status_result;
  END IF;
  active_result := public.public_business_is_active('synthetic-barber-admin-test');
  IF active_result IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Business active lookup returned %, expected false after suspension', active_result;
  END IF;

  IF has_column_privilege('authenticated', 'public.profiles', 'business_status', 'INSERT')
     OR has_column_privilege('authenticated', 'public.profiles', 'business_status', 'UPDATE') THEN
    RAISE EXCEPTION 'Owner can directly set or change platform activation status';
  END IF;
  BEGIN
    INSERT INTO phase2_private.platform_admins(user_id)
    VALUES ('8f000000-0000-4000-8000-000000000202');
    RAISE EXCEPTION 'Authenticated user self-granted platform admin access';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END;
$admin_test$;

RESET ROLE;
SET LOCAL ROLE anon;
DO $anonymous_signup_test$
BEGIN
  BEGIN
    INSERT INTO public.profiles(id, business_name, slug)
    VALUES ('8f000000-0000-4000-8000-000000000205', 'Anonymous attempt', 'anonymous-signup-test');
    RAISE EXCEPTION 'Anonymous profile creation was allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.platform_admin_check();
    RAISE EXCEPTION 'Anonymous platform admin check was allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$anonymous_signup_test$;

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','8f000000-0000-4000-8000-000000000202',true);
DO $owner_signup_test$
DECLARE
  changed integer;
BEGIN
  BEGIN
    INSERT INTO public.profiles(id, business_name, slug)
    VALUES ('8f000000-0000-4000-8000-000000000205', 'Foreign profile attempt', 'foreign-signup-test');
    RAISE EXCEPTION 'Authenticated owner created another user''s profile';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.profiles(id, business_name, slug)
    VALUES ('8f000000-0000-4000-8000-000000000202', 'Slug claim attempt', 'synthetic-trainer-admin-test');
    RAISE EXCEPTION 'Authenticated owner claimed another business slug';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.profiles(id, business_name, slug, business_status)
    VALUES ('8f000000-0000-4000-8000-000000000202', 'Activation attempt', 'activation-signup-test', 'active');
    RAISE EXCEPTION 'Authenticated owner assigned an active status during signup';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  INSERT INTO public.profiles(id, business_name, slug, weekly_hours, business_type)
  VALUES ('8f000000-0000-4000-8000-000000000202','New owner signup test','new-owner-signup-admin-test','{}','barber');
  UPDATE public.profiles SET business_name = 'Unauthorized change'
  WHERE id = '8f000000-0000-4000-8000-000000000203';
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed <> 0 THEN
    RAISE EXCEPTION 'Authenticated owner modified another business profile';
  END IF;
  BEGIN
    UPDATE public.profiles SET business_status = 'active'
    WHERE id = '8f000000-0000-4000-8000-000000000202';
    RAISE EXCEPTION 'Authenticated owner activated their business';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$owner_signup_test$;

RESET ROLE;
DO $signup_default_test$
BEGIN
  IF (SELECT business_status FROM public.profiles
      WHERE id = '8f000000-0000-4000-8000-000000000202') <> 'suspended' THEN
    RAISE EXCEPTION 'New profile insert did not default to suspended';
  END IF;
  IF (SELECT business_name FROM public.profiles
      WHERE id = '8f000000-0000-4000-8000-000000000203') <> 'Synthetic Trainer Business'
     OR EXISTS (SELECT 1 FROM public.profiles WHERE id = '8f000000-0000-4000-8000-000000000205') THEN
    RAISE EXCEPTION 'Foreign profile was altered or created by a signup attempt';
  END IF;
END;
$signup_default_test$;

INSERT INTO public.services(id, profile_id, name, duration_minutes, price, is_active) VALUES
 ('8f000000-0000-4000-8000-000000000221','8f000000-0000-4000-8000-000000000204','Admin test service',30,100,true);

DO $suspended_booking_test$
BEGIN
  IF EXISTS (SELECT 1 FROM public.public_booking_catalog('synthetic-barber-admin-test'))
     OR public.public_business_is_active('synthetic-barber-admin-test') IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Suspended business remained in the public catalog';
  END IF;

  BEGIN
    INSERT INTO public.appointments (
      id, profile_id, service_id, customer_name, customer_phone,
      start_time, end_time, status, duration_minutes_snapshot
    ) VALUES (
      '8f000000-0000-4000-8000-000000000231',
      '8f000000-0000-4000-8000-000000000204',
      '8f000000-0000-4000-8000-000000000221',
      'Synthetic admin test', '+972501234567',
      TIMESTAMPTZ '2037-01-01 10:00:00+00', TIMESTAMPTZ '2037-01-01 10:30:00+00',
      'scheduled', 30
    );
    RAISE EXCEPTION 'Suspended business accepted a booking';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  IF EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id = '8f000000-0000-4000-8000-000000000231'
  ) THEN
    RAISE EXCEPTION 'Suspended business appointment remained after rejected insert';
  END IF;
END;
$suspended_booking_test$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','8f000000-0000-4000-8000-000000000202',true);
DO $non_admin_test$
BEGIN
  IF public.platform_admin_check() IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Ordinary owner was incorrectly recognized as platform admin';
  END IF;
  BEGIN
    PERFORM public.platform_admin_list_businesses(10, 0);
    RAISE EXCEPTION 'Non-admin business listing was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    PERFORM public.platform_admin_create_business(
      '8f000000-0000-4000-8000-000000000203',
      'Unauthorized Business',
      'unauthorized-admin-test',
      'barber'
    );
    RAISE EXCEPTION 'Non-admin business creation was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    PERFORM public.platform_admin_set_business_status(
      '8f000000-0000-4000-8000-000000000204',
      'active'
    );
    RAISE EXCEPTION 'Non-admin business activation was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END;
$non_admin_test$;

RESET ROLE;
DO $grant_test$
BEGIN
  IF (SELECT count(*) FROM phase2_private.platform_admin_audit_log
      WHERE actor_user_id = '8f000000-0000-4000-8000-000000000201'
        AND action = 'business_created') <> 2
     OR (SELECT count(*) FROM phase2_private.platform_admin_audit_log
         WHERE actor_user_id = '8f000000-0000-4000-8000-000000000201'
           AND action = 'business_activated') <> 1
     OR (SELECT count(*) FROM phase2_private.platform_admin_audit_log
         WHERE actor_user_id = '8f000000-0000-4000-8000-000000000201'
           AND action = 'business_suspended') <> 1 THEN
    RAISE EXCEPTION 'Admin business actions or status transitions were not fully audited';
  END IF;
  IF has_function_privilege('anon', 'public.platform_admin_check()', 'EXECUTE')
      OR has_function_privilege('anon', 'public.platform_admin_list_businesses(integer,integer)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
      OR has_function_privilege('anon', 'public.platform_admin_set_business_status(uuid,text)', 'EXECUTE')
      OR has_function_privilege('authenticator', 'public.platform_admin_check()', 'EXECUTE')
      OR has_function_privilege('authenticator', 'public.platform_admin_list_businesses(integer,integer)', 'EXECUTE')
      OR has_function_privilege('authenticator', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
      OR has_function_privilege('authenticator', 'public.platform_admin_set_business_status(uuid,text)', 'EXECUTE')
      OR has_function_privilege('service_role', 'public.platform_admin_check()', 'EXECUTE')
      OR has_function_privilege('service_role', 'public.platform_admin_list_businesses(integer,integer)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
      OR has_function_privilege('service_role', 'public.platform_admin_set_business_status(uuid,text)', 'EXECUTE')
      OR has_function_privilege('booking_api', 'public.platform_admin_check()', 'EXECUTE')
      OR has_function_privilege('booking_api', 'public.platform_admin_list_businesses(integer,integer)', 'EXECUTE')
      OR has_function_privilege('booking_api', 'public.platform_admin_create_business(uuid,text,text,text)', 'EXECUTE')
      OR has_function_privilege('booking_api', 'public.platform_admin_set_business_status(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Platform admin RPC grants include an unintended role';
  END IF;
END;
$grant_test$;

ROLLBACK;
SELECT 'PASS: admin authorization, business invitation record, activation, suspended booking guard, audit, and denied non-admin access; transaction rolled back' AS result;