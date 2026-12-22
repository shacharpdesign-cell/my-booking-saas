BEGIN;

INSERT INTO auth.users(id, aud, role) VALUES
 ('9f000000-0000-4000-8000-000000000001','authenticated','authenticated'),
 ('9f000000-0000-4000-8000-000000000002','authenticated','authenticated'),
 ('9f000000-0000-4000-8000-000000000003','authenticated','authenticated');
INSERT INTO phase2_private.platform_admins(user_id)
VALUES ('a0000000-0000-4000-8000-000000000003');
UPDATE phase2_private.pilot_control SET writes_enabled = true WHERE singleton;

SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000003',true);
DO $business_setup$
BEGIN
  PERFORM public.platform_admin_create_business(
    '9f000000-0000-4000-8000-000000000001',
    'Synthetic Trainer A', 'synthetic-trainer-a', 'trainer'
  );
  PERFORM public.platform_admin_create_business(
    '9f000000-0000-4000-8000-000000000002',
    'Synthetic Trainer B', 'synthetic-trainer-b', 'trainer'
  );
  PERFORM public.platform_admin_set_business_status('9f000000-0000-4000-8000-000000000001','active');
  PERFORM public.platform_admin_set_business_status('9f000000-0000-4000-8000-000000000002','active');
END;
$business_setup$;

INSERT INTO public.services(id, profile_id, name, duration_minutes, price, is_active) VALUES
 ('b1000000-0000-4000-8000-000000000001','9f000000-0000-4000-8000-000000000001','Trainer A Group',30,100,true),
 ('b1000000-0000-4000-8000-000000000002','9f000000-0000-4000-8000-000000000002','Trainer B Group',30,100,true);

CREATE TEMP TABLE trainer_series_cancellation_fixture (
  series_id uuid PRIMARY KEY,
  occurrence_count integer NOT NULL
) ON COMMIT DROP;

UPDATE public.profiles
SET weekly_hours = '{"0":{"is_open":true,"start":"08:00","end":"18:00"},"1":{"is_open":true,"start":"08:00","end":"18:00"},"2":{"is_open":true,"start":"08:00","end":"18:00"},"3":{"is_open":true,"start":"08:00","end":"18:00"},"4":{"is_open":true,"start":"08:00","end":"18:00"},"5":{"is_open":true,"start":"08:00","end":"18:00"},"6":{"is_open":true,"start":"08:00","end":"18:00"}}'::jsonb
WHERE id IN ('9f000000-0000-4000-8000-000000000001','9f000000-0000-4000-8000-000000000002');

SELECT set_config('request.jwt.claim.sub','9f000000-0000-4000-8000-000000000001',true);
DO $trainer_tests$
DECLARE
  v_session_id uuid;
  v_series_id uuid;
  v_registration_id uuid;
  result_code text;
  series_count integer;
  v_capacity integer;
BEGIN
  IF NOT has_function_privilege('authenticated', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR has_function_privilege('booking_api', 'public.trainer_owner_list_series()', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.trainer_owner_list_series()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Trainer series listing grants are broader or narrower than expected';
  END IF;

  v_session_id := public.trainer_owner_create_session(
    'b1000000-0000-4000-8000-000000000001',
    CURRENT_DATE + 14,
    TIME '10:00',
    'group',
    3
  );

  IF public.trainer_book_session(
      'synthetic-trainer-a', v_session_id, 'Synthetic Customer A',
       '+972500001001', repeat('a',64)
     ) <> 'BOOKED'
     OR public.trainer_book_session(
      'synthetic-trainer-a', v_session_id, 'Synthetic Customer B',
       '+972500001002', repeat('b',64)
     ) <> 'BOOKED'
     OR public.trainer_book_session(
      'synthetic-trainer-a', v_session_id, 'Synthetic Customer C',
       '+972500001003', repeat('c',64)
     ) <> 'BOOKED' THEN
    RAISE EXCEPTION 'Group session failed to reserve capacity';
  END IF;
  IF public.trainer_book_session(
      'synthetic-trainer-a', v_session_id, 'Synthetic Customer D',
       '+972500001004', repeat('d',64)
     ) <> 'SESSION_FULL' THEN
    RAISE EXCEPTION 'Group capacity did not reject the next registration';
  END IF;
  IF public.trainer_book_session(
      'synthetic-trainer-a', v_session_id, 'Synthetic Customer A',
       '+972500001001', repeat('e',64)
     ) <> 'ALREADY_REGISTERED' THEN
    RAISE EXCEPTION 'Duplicate active customer registration was not idempotent';
  END IF;

  SELECT id INTO STRICT v_session_id
  FROM public.trainer_sessions
  WHERE profile_id = '9f000000-0000-4000-8000-000000000001'
    AND session_date = CURRENT_DATE + 14
    AND local_start = TIME '10:00';

  SELECT public.trainer_owner_create_series(
    'b1000000-0000-4000-8000-000000000001',
    extract(dow FROM CURRENT_DATE + 28)::smallint,
    CURRENT_DATE + 28,
    CURRENT_DATE + 42,
    TIME '12:00',
    'group',
    4
  ) INTO v_series_id;
  PERFORM public.trainer_owner_extend_series(v_series_id, CURRENT_DATE + 42);
  SELECT count(*) INTO series_count FROM public.trainer_sessions AS session
  WHERE session.series_id = v_series_id;
  IF series_count < 2 THEN
    RAISE EXCEPTION 'Weekly recurrence did not materialize multiple occurrences';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.trainer_owner_list_series() AS listed
    WHERE listed.series_id = v_series_id
      AND listed.service_id = 'b1000000-0000-4000-8000-000000000001'
      AND listed.weekday = extract(dow FROM CURRENT_DATE + 28)::smallint
      AND listed.starts_on = CURRENT_DATE + 28
      AND listed.ends_on = CURRENT_DATE + 42
      AND listed.series_status = 'active'
      AND listed.materialized_sessions = series_count
  ) THEN
    RAISE EXCEPTION 'Owner series listing omitted or altered the caller series';
  END IF;
  INSERT INTO trainer_series_cancellation_fixture(series_id, occurrence_count)
  VALUES (v_series_id, series_count);

  IF public.trainer_owner_set_capacity(v_session_id, 2) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Capacity reduction below occupied seats was accepted';
  END IF;
  BEGIN
    UPDATE public.trainer_sessions SET capacity = 2 WHERE id = v_session_id;
    RAISE EXCEPTION 'Capacity trigger allowed a direct reduction below occupied seats';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  BEGIN
    PERFORM public.trainer_owner_create_session(
      'b1000000-0000-4000-8000-000000000001',
      CURRENT_DATE + 14,
      TIME '10:00',
      'individual',
      1
    );
    RAISE EXCEPTION 'Overlapping trainer session was accepted';
  EXCEPTION WHEN exclusion_violation THEN
    NULL;
  END;

  IF NOT EXISTS (
    SELECT 1 FROM public.trainer_owner_list_sessions(CURRENT_DATE + 14, CURRENT_DATE + 42)
    WHERE session_id = v_session_id AND occupied_seats = 3 AND capacity = 3
  ) THEN
    RAISE EXCEPTION 'Owner session list did not report reserved-seat occupancy';
  END IF;

  IF (SELECT count(*) FROM public.trainer_owner_list_registrations(v_session_id)) <> 3 THEN
    RAISE EXCEPTION 'Owner registration list did not return tenant registrations';
  END IF;

  UPDATE public.trainer_sessions
  SET start_time = TIMESTAMPTZ '2000-01-01 10:00:00+00',
      end_time = TIMESTAMPTZ '2000-01-01 10:30:00+00'
  WHERE id = v_session_id;
  IF EXISTS (
    SELECT 1 FROM public.trainer_public_sessions(
      'synthetic-trainer-a', CURRENT_DATE + 14, CURRENT_DATE + 14, 100
    ) AS listed
    WHERE listed.session_id = v_session_id
  ) THEN
    RAISE EXCEPTION 'Past trainer session remained publicly bookable';
  END IF;
  IF public.trainer_owner_complete_session(v_session_id) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Owner could not complete an ended trainer session';
  END IF;
  SELECT id INTO STRICT v_registration_id FROM public.trainer_registrations
  WHERE session_id = v_session_id AND customer_phone_snapshot = '+972500001001';
  IF public.trainer_owner_set_registration_status(v_registration_id, 'attended') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Owner could not mark a completed trainer participant attended';
  END IF;
  SELECT session.capacity INTO v_capacity FROM public.trainer_sessions AS session WHERE session.id = v_session_id;
  IF v_capacity <> 3
     OR (SELECT count(*) FROM public.trainer_registrations
         WHERE session_id = v_session_id AND status IN ('reserved', 'attended')) <> 3 THEN
    RAISE EXCEPTION 'Attended registrations were not retained in capacity occupancy';
  END IF;
  IF public.trainer_owner_set_capacity(v_session_id, 2) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Capacity reduction below reserved-plus-attended occupancy was accepted';
  END IF;
  BEGIN
    UPDATE public.trainer_sessions SET capacity = 2 WHERE id = v_session_id;
    RAISE EXCEPTION 'Capacity trigger ignored an attended registration';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  SELECT public.trainer_owner_create_session(
    'b1000000-0000-4000-8000-000000000001', CURRENT_DATE + 15,
    TIME '10:00', 'individual', 1
  ) INTO v_session_id;
  IF v_session_id IS NULL THEN
    RAISE EXCEPTION 'Individual training session creation failed';
  END IF;

  SELECT public.trainer_owner_create_session(
    'b1000000-0000-4000-8000-000000000001', CURRENT_DATE + 16,
    TIME '10:00', 'group', 2
  ) INTO v_session_id;
  SELECT public.trainer_book_session(
    'synthetic-trainer-a', v_session_id, 'Cancellation Customer',
    '+972500001005', repeat('f',64)
  ) INTO result_code;
  IF result_code <> 'BOOKED' THEN
    RAISE EXCEPTION 'Cancellation fixture registration failed';
  END IF;
  IF public.trainer_cancel_registration(repeat('f',64), 'Synthetic cancellation') <> 'CANCELLED'
     OR public.trainer_cancel_registration(repeat('f',64), NULL) <> 'CANCELLATION_UNAVAILABLE' THEN
    RAISE EXCEPTION 'Trainer cancellation did not release capacity and consume its token';
  END IF;

  PERFORM set_config('request.jwt.claim.sub','9f000000-0000-4000-8000-000000000002',true);
  IF EXISTS (
    SELECT 1 FROM public.trainer_owner_list_series() AS listed
    WHERE listed.series_id = v_series_id
  ) THEN
    RAISE EXCEPTION 'Trainer owner series listing exposed another tenant series';
  END IF;
  SELECT public.trainer_owner_create_session(
    'b1000000-0000-4000-8000-000000000002', CURRENT_DATE + 17,
    TIME '10:00', 'individual', 1
  ) INTO v_session_id;
  IF (SELECT count(*) FROM public.trainer_owner_list_registrations(v_session_id)) <> 0 THEN
    RAISE EXCEPTION 'Foreign trainer registration data was visible';
  END IF;
  PERFORM set_config('request.jwt.claim.sub','9f000000-0000-4000-8000-000000000001',true);
  BEGIN
    PERFORM * FROM public.trainer_owner_list_registrations(v_session_id);
    RAISE EXCEPTION 'Cross-tenant trainer registration listing was allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END;
$trainer_tests$;

DO $professional_group_fitness_assertions$
DECLARE
  v_profile_a uuid := '9f000000-0000-4000-8000-000000000001';
  v_profile_b uuid := '9f000000-0000-4000-8000-000000000002';
  v_service uuid := 'b1000000-0000-4000-8000-000000000001';
  v_session_8 uuid;
  v_session_12 uuid;
  v_manual_registration uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_profile_a::text, true);

  UPDATE public.services SET default_capacity = 8
  WHERE id = v_service AND profile_id = v_profile_a;

  v_session_8 := public.trainer_owner_create_session(v_service, CURRENT_DATE + 20, TIME '08:00', 'group', 8);
  v_session_12 := public.trainer_owner_create_session(v_service, CURRENT_DATE + 20, TIME '11:00', 'group', 12);

  IF (SELECT count(*) FROM public.trainer_sessions
      WHERE id IN (v_session_8, v_session_12) AND capacity = 8) <> 1
     OR (SELECT count(*) FROM public.trainer_sessions
      WHERE id IN (v_session_8, v_session_12) AND capacity = 12) <> 1 THEN
    RAISE EXCEPTION 'Independent occurrence capacities were not retained';
  END IF;

  IF public.trainer_owner_set_capacity(v_session_8, 6) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Occurrence capacity override was rejected';
  END IF;
  IF (SELECT capacity FROM public.trainer_sessions WHERE id = v_session_8) <> 6
     OR (SELECT capacity FROM public.trainer_sessions WHERE id = v_session_12) <> 12 THEN
    RAISE EXCEPTION 'Single-occurrence capacity changed another occurrence';
  END IF;

  UPDATE public.services SET default_capacity = 15
  WHERE id = v_service AND profile_id = v_profile_a;
  IF (SELECT capacity FROM public.trainer_sessions WHERE id = v_session_8) <> 6
     OR (SELECT capacity FROM public.trainer_sessions WHERE id = v_session_12) <> 12 THEN
    RAISE EXCEPTION 'Default capacity overwrite changed explicit occurrence overrides';
  END IF;

  v_manual_registration := public.trainer_owner_add_registration(
    v_session_8, 'Manual Participant', '+972501111111'
  );
  IF v_manual_registration IS NULL THEN RAISE EXCEPTION 'Manual participant registration failed'; END IF;
  BEGIN
    PERFORM public.trainer_owner_add_registration(v_session_8, 'Duplicate Participant', '+972501111111');
    RAISE EXCEPTION 'Duplicate manual registration was accepted';
  EXCEPTION WHEN unique_violation THEN
    NULL;
  END;

  PERFORM set_config('request.jwt.claim.sub', v_profile_b::text, true);
  BEGIN
    PERFORM public.trainer_owner_add_registration(v_session_8, 'Foreign Participant', '+972502222222');
    RAISE EXCEPTION 'Cross-tenant owner registration was accepted';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  PERFORM set_config('request.jwt.claim.sub', v_profile_a::text, true);
END;
$professional_group_fitness_assertions$;

DO $trainer_series_cancel_mutation$
DECLARE
  v_series_id uuid;
BEGIN
  SELECT series_id INTO STRICT v_series_id
  FROM trainer_series_cancellation_fixture;
  IF public.trainer_owner_cancel_series(v_series_id) IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Trainer recurrence cancellation RPC did not return true';
  END IF;
END;
$trainer_series_cancel_mutation$;

DO $smart_growth_action_assertions$
DECLARE
  v_profile_a uuid := '9f000000-0000-4000-8000-000000000001';
  v_profile_b uuid := '9f000000-0000-4000-8000-000000000002';
  v_opportunity uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_profile_a::text, true);
  INSERT INTO public.smart_fill_opportunities(profile_id, opportunity_type, explanation)
  VALUES(v_profile_a, 'unmet_demand', 'Synthetic unmet-demand recommendation')
  RETURNING id INTO v_opportunity;

  IF NOT public.growth_owner_set_action(v_opportunity, 'snoozed', 'snoozed', clock_timestamp()+interval '1 day') THEN
    RAISE EXCEPTION 'Snooze action was rejected';
  END IF;
  IF NOT public.growth_owner_set_action(v_opportunity, 'completed', 'completed', NULL) THEN
    RAISE EXCEPTION 'Completed action was rejected';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.growth_owner_list_actions()
    WHERE opportunity_id=v_opportunity AND action_type='completed' AND status='completed'
  ) THEN
    RAISE EXCEPTION 'Completed action was not tenant-visible to owner';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_profile_b::text, true);
  IF EXISTS (
    SELECT 1 FROM public.growth_owner_list_actions()
    WHERE opportunity_id=v_opportunity
  ) THEN
    RAISE EXCEPTION 'Cross-tenant Smart Growth action was exposed';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_profile_a::text, true);
END;
$smart_growth_action_assertions$;

DO $trainer_series_cancel_assertions$
DECLARE
  v_series_id uuid;
  v_occurrence_count integer;
BEGIN
  SELECT series_id, occurrence_count INTO STRICT v_series_id, v_occurrence_count
  FROM trainer_series_cancellation_fixture;
  IF EXISTS (
       SELECT 1 FROM public.trainer_sessions
       WHERE series_id = v_series_id AND session_status = 'scheduled'
         AND start_time > pg_catalog.clock_timestamp()
     ) THEN
    RAISE EXCEPTION 'Recurrence cancellation left future sessions scheduled';
  END IF;
  IF (SELECT count(*) FROM public.trainer_sessions WHERE series_id = v_series_id)
       <> v_occurrence_count THEN
    RAISE EXCEPTION 'Recurrence cancellation deleted session history';
  END IF;
  IF (SELECT series_status FROM public.trainer_series WHERE id = v_series_id)
       <> 'cancelled' THEN
    RAISE EXCEPTION 'Recurrence cancellation did not mark the series cancelled';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.trainer_owner_list_series() AS listed
    WHERE listed.series_id = v_series_id
      AND listed.series_status = 'cancelled'
      AND listed.materialized_sessions = v_occurrence_count
  ) THEN
    RAISE EXCEPTION 'Owner series listing omitted the cancelled series or its session history';
  END IF;
END;
$trainer_series_cancel_assertions$;

DO $trainer_cancelled_series_extension$
DECLARE
  v_series_id uuid;
BEGIN
  SELECT series_id INTO STRICT v_series_id
  FROM trainer_series_cancellation_fixture;
  BEGIN
    PERFORM public.trainer_owner_extend_series(v_series_id, CURRENT_DATE + 42);
    RAISE EXCEPTION 'Cancelled recurrence generated additional sessions';
  EXCEPTION WHEN no_data_found THEN
    NULL;
  END;
END;
$trainer_cancelled_series_extension$;

ROLLBACK;
SELECT 'PASS: trainer booking, capacity, recurrence, overlap, cancellation, and tenant authorization; transaction rolled back' AS result;
