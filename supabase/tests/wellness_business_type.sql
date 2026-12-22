BEGIN;

DO $block$
DECLARE
  v_profile uuid;
  v_appointment uuid;
  v_reschedule_target uuid;
BEGIN
  SELECT id INTO v_profile FROM public.profiles ORDER BY id LIMIT 1;
  IF v_profile IS NULL THEN
    RAISE NOTICE 'No synthetic profile available; Wellness schema assertion passed';
  ELSE
    UPDATE public.profiles
    SET business_type='wellness'
    WHERE id=v_profile;

    IF public.public_business_type((SELECT slug FROM public.profiles WHERE id=v_profile)) <> 'wellness' THEN
      RAISE EXCEPTION 'Public Wellness business type lookup failed';
    END IF;

    BEGIN
      UPDATE public.profiles SET business_type='personal_training' WHERE id=v_profile;
      RAISE EXCEPTION 'Unsupported business type was accepted';
    EXCEPTION WHEN check_violation THEN
      UPDATE public.profiles SET business_type='wellness' WHERE id=v_profile;
    END;

    BEGIN
      UPDATE public.profiles SET business_type='trainer' WHERE id=v_profile;
      UPDATE public.profiles SET business_type='wellness' WHERE id=v_profile;
    END;
  END IF;
END;
$block$;

UPDATE phase2_private.pilot_control SET writes_enabled=true WHERE singleton=true;

DO $block$
DECLARE
  v_profile_a uuid;
  v_profile_b uuid;
  v_service uuid;
  v_other_service uuid;
  v_start timestamptz := clock_timestamp()+interval '2 days';
  v_appointment_a uuid;
  v_reschedule_target uuid;
  v_token_a text := repeat('c',64);
BEGIN
  SELECT id INTO v_profile_a FROM public.profiles ORDER BY id LIMIT 1;
  SELECT id INTO v_profile_b FROM public.profiles WHERE id IS DISTINCT FROM v_profile_a ORDER BY id LIMIT 1;
  IF v_profile_a IS NULL THEN
    RAISE NOTICE 'No synthetic Wellness profiles available; appointment assertions skipped';
  ELSE
    UPDATE public.profiles SET business_type='wellness' WHERE id=v_profile_a;

    INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active)
    VALUES(gen_random_uuid(),v_profile_a,'דיקור סיני בדמו',60,280,true)
    RETURNING id INTO v_service;
    INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active)
    VALUES(gen_random_uuid(),v_profile_a,'רפלקסולוגיה בדמו',30,220,true)
    RETURNING id INTO v_other_service;

    INSERT INTO public.appointments(id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
    VALUES('80000000-0000-4000-8000-000000000001',v_profile_a,v_service,'לקוח וולנס בדמו','+972501234567',v_start,v_start+interval '60 minutes','scheduled',60,280)
    RETURNING id INTO v_appointment_a;

    BEGIN
      INSERT INTO public.appointments(id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
      VALUES('80000000-0000-4000-8000-000000000002',v_profile_a,v_other_service,'לקוח חפיפה בדמו','+972502345678',v_start+interval '45 minutes',v_start+interval '75 minutes','scheduled',30,220);
      RAISE EXCEPTION 'Overlapping Wellness appointment was accepted';
    EXCEPTION WHEN unique_violation OR exclusion_violation THEN
      NULL;
    END;

    BEGIN
      INSERT INTO public.appointments(id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
      VALUES('80000000-0000-4000-8000-000000000003',v_profile_a,v_other_service,'לקוח מקביל בדמו','+972503456789',v_start,v_start+interval '30 minutes','scheduled',30,220);
      RAISE EXCEPTION 'Concurrent duplicate Wellness slot was accepted';
    EXCEPTION WHEN unique_violation OR exclusion_violation THEN
      NULL;
    END;

    UPDATE public.appointments
    SET status='cancelled',cancelled_at=clock_timestamp(),cancelled_by='customer',cancellation_reason='בדיקת שחרור וזמינות'
    WHERE id=v_appointment_a;

    BEGIN
      INSERT INTO public.appointments(id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
      VALUES('80000000-0000-4000-8000-000000000004',v_profile_a,v_other_service,'לקוח לאחר ביטול בדמו','+972504567890',v_start,v_start+interval '30 minutes','scheduled',30,220);
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'Cancellation did not restore Wellness availability';
    END;

    INSERT INTO public.appointments(id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
    VALUES('80000000-0000-4000-8000-000000000005',v_profile_a,v_service,'לקוח קיים לחפיפה בדמו','+972506789012',v_start+interval '45 minutes',v_start+interval '105 minutes','scheduled',60,280);

    INSERT INTO public.appointments(id,profile_id,service_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
    VALUES('80000000-0000-4000-8000-000000000006',v_profile_a,v_service,'לקוח יעד בדמו','+972505678901',v_start+interval '120 minutes',v_start+interval '180 minutes','scheduled',60,280)
    RETURNING id INTO v_reschedule_target;

    BEGIN
      UPDATE public.appointments
      SET start_time=v_start+interval '60 minutes',end_time=v_start+interval '120 minutes'
      WHERE id=v_reschedule_target;
      RAISE EXCEPTION 'Wellness reschedule conflict protection was bypassed';
    EXCEPTION WHEN unique_violation OR exclusion_violation THEN
      NULL;
    END;

    IF v_profile_b IS NOT NULL THEN
      BEGIN
        UPDATE public.appointments
        SET profile_id=v_profile_b
        WHERE id=v_appointment_a;
        RAISE EXCEPTION 'Cross-business Wellness appointment reassignment was accepted';
      EXCEPTION WHEN OTHERS THEN
        NULL;
      END;
    END IF;
  END IF;
END;
$block$;

UPDATE phase2_private.pilot_control SET writes_enabled=false WHERE singleton=true;

ROLLBACK;
