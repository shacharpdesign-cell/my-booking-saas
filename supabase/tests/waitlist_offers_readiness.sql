BEGIN;

DO $block$
BEGIN
  IF NOT pg_catalog.has_function_privilege('booking_api','public.growth_capture_request_with_offer_consent(text,uuid,uuid,text,text,date[],time,time,text,text,boolean,boolean)','EXECUTE') THEN
    RAISE EXCEPTION 'booking_api waitlist capture grant missing';
  END IF;
END;
$block$;

UPDATE phase2_private.pilot_control SET writes_enabled=true WHERE singleton=true;

DO $block$
BEGIN
  IF to_regclass('public.availability_offers') IS NULL
     OR to_regclass('public.business_readiness') IS NULL
     OR to_regclass('public.waitlist_offer_actions') IS NULL THEN
    RAISE EXCEPTION 'Waitlist readiness tables missing';
  END IF;
  IF to_regprocedure('public.owner_assess_business_readiness()') IS NULL
     OR to_regprocedure('public.owner_waitlist_list(text,integer)') IS NULL
     OR to_regprocedure('public.owner_create_availability_offer(uuid,uuid,text,uuid,uuid,date,time,time,timestamptz)') IS NULL
     OR to_regprocedure('public.public_validate_availability_offer(text)') IS NULL
     OR to_regprocedure('public.public_accept_availability_offer(text)') IS NULL THEN
    RAISE EXCEPTION 'Waitlist readiness RPCs missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger
    WHERE tgrelid='public.availability_offers'::regclass
      AND tgname='phase2b_pilot_write_gate_availability_offers'
      AND NOT tgisinternal AND tgenabled='O'
  ) THEN RAISE EXCEPTION 'Availability offer pilot write gate missing'; END IF;
END;
$block$;

DO $block$
DECLARE
  v_profile_a uuid := 'a0000000-0000-4000-8000-000000000001';
  v_profile_b uuid := 'a0000000-0000-4000-8000-000000000002';
  v_profile_w uuid := 'a0000000-0000-4000-8000-000000000003';
  v_service_a uuid := 'b0000000-0000-4000-8000-000000000001';
  v_service_b uuid := 'b0000000-0000-4000-8000-000000000011';
  v_request_a uuid;
  v_request_b uuid;
  v_request_w uuid;
  v_request_f uuid;
  v_opportunity_a uuid;
  v_opportunity_b uuid;
  v_opportunity_w uuid;
  v_opportunity_f uuid;
  v_offer_a uuid;
  v_offer_b uuid;
  v_offer_w uuid;
  v_offer_f uuid;
  v_token_a text := repeat('a',64);
  v_token_b text := repeat('b',64);
  v_token_w text := repeat('c',64);
  v_token_f text := repeat('d',64);
  v_token_beauty text := repeat('9',64);
  v_request_offer_declined uuid;
  v_accept text;
  v_reg uuid;
  v_service_w uuid := 'b0000000-0000-4000-8000-000000000031';
  v_service_f uuid := 'b0000000-0000-4000-8000-000000000032';
  v_session_f uuid := 'd0000000-0000-4000-8000-000000000032';
  v_visible integer;
  v_consent_blocked boolean := false;
  v_pilot_blocked boolean := false;
  v_request_conflict uuid;
  v_offer_conflict uuid;
  v_opportunity_conflict uuid;
  v_token_conflict text := repeat('7',64);
  v_request_full uuid;
  v_request_expired uuid;
  v_opportunity_expired uuid;
  v_offer_expired uuid;
  v_token_expired text := repeat('5',64);
  v_offer_full uuid;
  v_fill_result text;
  v_opportunity_full uuid;
  v_token_full text := repeat('8',64);
BEGIN
  UPDATE public.profiles SET business_status='active', business_type='barber' WHERE id=v_profile_a;
  UPDATE public.profiles SET business_status='active', business_type='beauty' WHERE id=v_profile_b;

  BEGIN
    PERFORM public.growth_capture_request_with_offer_consent('fixture-business-a',v_service_a,NULL,'NO CONSENT','+972500000001','{}'::date[],NULL,NULL,'phone',repeat('e',64),false,false);
  EXCEPTION WHEN SQLSTATE '22023' THEN
    v_consent_blocked := true;
  END;
  IF NOT v_consent_blocked THEN RAISE EXCEPTION 'Waitlist enrollment accepted without explicit consent'; END IF;

  v_request_a := public.growth_capture_request_with_offer_consent('fixture-business-a',v_service_a,NULL,'BARBER WAITLIST','+972500000002','{2027-01-10}'::date[],'10:00','12:00','phone',v_token_a,true,true);
  IF v_request_a IS NULL THEN RAISE EXCEPTION 'Barber waitlist enrollment failed'; END IF;
  v_request_offer_declined := public.growth_capture_request_with_offer_consent('fixture-business-a',v_service_a,NULL,'NO AVAILABILITY CONSENT','+972500000003','{2027-01-10}'::date[],'10:00','12:00','phone',repeat('f',64),true,false);
  IF NOT EXISTS (SELECT 1 FROM public.booking_requests WHERE id=v_request_offer_declined AND consent_at IS NOT NULL AND offer_consent=false) THEN
    RAISE EXCEPTION 'Missing availability-offer consent was not persisted false';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.booking_requests WHERE id=v_request_a AND consent_at IS NOT NULL AND offer_consent=true AND management_token_hash=v_token_a) THEN
    RAISE EXCEPTION 'Barber waitlist consent/token was not persisted';
  END IF;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  IF NOT EXISTS (SELECT 1 FROM public.owner_waitlist_list(NULL,100) WHERE request_id=v_request_a) THEN RAISE EXCEPTION 'Owner waitlist list tenant visibility failed'; END IF;
  RESET ROLE;

  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,service_id,opportunity_date,opportunity_start,opportunity_end,estimated_value,explanation)
  VALUES(gen_random_uuid(),v_profile_a,'cancelled_slot',v_service_a,'2027-01-10','10:00','10:30',120,'Synthetic barber waitlist offer')
  RETURNING id INTO v_opportunity_a;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  v_offer_a := public.owner_create_availability_offer(v_request_a,v_opportunity_a,v_token_a,v_service_a,NULL,'2027-01-10','10:00','10:30',clock_timestamp()+interval '48 hours');
  RESET ROLE;

  IF NOT EXISTS (SELECT 1 FROM public.availability_offers WHERE id=v_offer_a AND token_hash=v_token_a AND status='offered') THEN RAISE EXCEPTION 'Secure barber offer was not created'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.waitlist_offer_actions WHERE offer_id=v_offer_a AND action_type='offered') THEN RAISE EXCEPTION 'Smart Growth offered action was not persisted'; END IF;

  v_accept := public.public_accept_availability_offer(v_token_a);
  IF v_accept<> 'ACCEPTED' THEN RAISE EXCEPTION 'Barber offer acceptance failed: %',v_accept; END IF;
  IF public.public_accept_availability_offer(v_token_a)<> 'ALREADY_ACCEPTED' THEN RAISE EXCEPTION 'Duplicate barber offer acceptance was not rejected'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.availability_offers WHERE id=v_offer_a AND status='accepted' AND accepted_appointment_id IS NOT NULL) THEN RAISE EXCEPTION 'Accepted barber appointment ID was not associated'; END IF;
  IF NOT EXISTS (SELECT 1 FROM phase2_private.appointment_cancellation_tokens c JOIN public.availability_offers o ON o.accepted_appointment_id=c.appointment_id WHERE o.id=v_offer_a AND c.token_hash=v_token_a AND c.expires_at>clock_timestamp()) THEN RAISE EXCEPTION 'Barber accepted appointment cancellation token missing'; END IF;

  v_request_conflict := public.growth_capture_request_with_offer_consent('fixture-business-a',v_service_a,NULL,'BARBER CONFLICT','+972500000004','{2027-01-10}'::date[],'10:00','10:30','phone',v_token_conflict,true,true);
  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,service_id,opportunity_date,opportunity_start,opportunity_end,explanation)
  VALUES(gen_random_uuid(),v_profile_a,'cancelled_slot',v_service_a,'2027-01-10','10:00','10:30','Synthetic barber conflict')
  RETURNING id INTO v_opportunity_conflict;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  v_offer_conflict := public.owner_create_availability_offer(v_request_conflict,v_opportunity_conflict,v_token_conflict,v_service_a,NULL,'2027-01-10','10:00','10:30',clock_timestamp()+interval '48 hours');
  RESET ROLE;
  IF public.public_accept_availability_offer(v_token_conflict) NOT IN ('SLOT_CONFLICT','BOOKING_FAILED') THEN RAISE EXCEPTION 'Barber slot conflict was not handled gracefully'; END IF;
  IF public.customer_cancel_appointment(v_token_a,'Synthetic waitlist cancellation')<> 'CANCELLED' THEN RAISE EXCEPTION 'Barber accepted appointment cancellation token failed'; END IF;

  v_request_b := public.growth_capture_request_with_offer_consent('fixture-business-b',v_service_b,NULL,'BEAUTY WITHDRAWN','+972500000020','{2027-01-11}'::date[],'10:15','12:15','phone',v_token_b,true,true);
  IF v_request_b IS NULL THEN RAISE EXCEPTION 'Beauty waitlist enrollment failed'; END IF;
  IF NOT public.growth_public_withdraw_request(v_token_b) THEN RAISE EXCEPTION 'Beauty waitlist withdrawal failed'; END IF;
  IF EXISTS (SELECT 1 FROM public.booking_requests WHERE id=v_request_b AND offer_consent=true AND status='withdrawn') THEN RAISE EXCEPTION 'Withdrawn consent remained active'; END IF;

  INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active)
  VALUES('b0000000-0000-4000-8000-000000000014',v_profile_b,'Synthetic beauty service',45,180,true)
  ON CONFLICT(id) DO NOTHING;
  v_request_b := public.growth_capture_request_with_offer_consent('fixture-business-b','b0000000-0000-4000-8000-000000000014',NULL,'BEAUTY WAITLIST','+972500000021','{2027-01-11}'::date[],'10:15','12:15','phone',v_token_beauty,true,true);
  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,service_id,opportunity_date,opportunity_start,opportunity_end,estimated_value,explanation)
  VALUES(gen_random_uuid(),v_profile_b,'cancelled_slot','b0000000-0000-4000-8000-000000000014','2027-01-11','10:15','11:00',180,'Synthetic beauty waitlist offer')
  RETURNING id INTO v_opportunity_b;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_b::text,true);
  v_offer_b := public.owner_create_availability_offer(v_request_b,v_opportunity_b,v_token_beauty,'b0000000-0000-4000-8000-000000000014',NULL,'2027-01-11','10:15','11:00',clock_timestamp()+interval '48 hours');
  RESET ROLE;
  v_accept := public.public_accept_availability_offer(v_token_beauty);
  IF v_accept<> 'ACCEPTED' THEN RAISE EXCEPTION 'Beauty offer acceptance failed: %',v_accept; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.availability_offers WHERE id=v_offer_b AND accepted_appointment_id IS NOT NULL) THEN RAISE EXCEPTION 'Beauty appointment ID was not associated'; END IF;

  INSERT INTO public.profiles(id,business_name,slug,business_type,business_status,address,weekly_hours,slot_interval_minutes)
  VALUES(v_profile_w,'WELLNESS WAITLIST','fixture-wellness','wellness','active','Synthetic wellness address','{"0":{"is_open":true,"start":"08:00","end":"18:00"},"1":{"is_open":true,"start":"08:00","end":"18:00"},"2":{"is_open":true,"start":"08:00","end":"18:00"},"3":{"is_open":true,"start":"08:00","end":"18:00"},"4":{"is_open":true,"start":"08:00","end":"18:00"},"5":{"is_open":true,"start":"08:00","end":"18:00"},"6":{"is_open":true,"start":"08:00","end":"18:00"}}'::jsonb,15)
  ON CONFLICT(id) DO UPDATE SET business_type='wellness',business_status='active';
  INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active)
  VALUES(v_service_w,v_profile_w,'Synthetic wellness service',60,250,true)
  ON CONFLICT(id) DO NOTHING;
  v_request_w := public.growth_capture_request_with_offer_consent('fixture-wellness',v_service_w,NULL,'WELLNESS WAITLIST','+972500000031','{2027-01-11}'::date[],'10:00','12:00','phone',v_token_w,true,true);
  IF v_request_w IS NULL THEN RAISE EXCEPTION 'Wellness waitlist enrollment failed'; END IF;
  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,service_id,opportunity_date,opportunity_start,opportunity_end,estimated_value,explanation)
  VALUES(gen_random_uuid(),v_profile_w,'cancelled_slot',v_service_w,'2027-01-11','10:00','11:00',250,'Synthetic wellness waitlist offer')
  RETURNING id INTO v_opportunity_w;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_w::text,true);
  v_offer_w := public.owner_create_availability_offer(v_request_w,v_opportunity_w,v_token_w,v_service_w,NULL,'2027-01-11','10:00','11:00',clock_timestamp()+interval '48 hours');
  RESET ROLE;
  v_accept := public.public_accept_availability_offer(v_token_w);
  IF v_accept<> 'ACCEPTED' THEN RAISE EXCEPTION 'Wellness offer acceptance failed: %',v_accept; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.availability_offers WHERE id=v_offer_w AND accepted_appointment_id IS NOT NULL) THEN RAISE EXCEPTION 'Wellness appointment ID was not associated'; END IF;

  INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active)
  VALUES(v_service_f,v_profile_a,'Synthetic fitness service',60,180,true)
  ON CONFLICT(id) DO NOTHING;
  UPDATE public.profiles SET business_type='trainer' WHERE id=v_profile_a;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  v_session_f := public.trainer_owner_create_session(v_service_f,'2027-01-12','10:00','group',2);
  RESET ROLE;
  v_request_f := public.growth_capture_request_with_offer_consent('fixture-business-a',NULL,v_session_f,'FITNESS WAITLIST','+972500000041','{2027-01-12}'::date[],'10:00','11:00','phone',v_token_f,true,true);
  IF v_request_f IS NULL THEN RAISE EXCEPTION 'Fitness waitlist enrollment failed'; END IF;
  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,session_id,opportunity_date,opportunity_start,opportunity_end,estimated_value,explanation)
  VALUES(gen_random_uuid(),v_profile_a,'low_occupancy',v_session_f,'2027-01-12','10:00','11:00',180,'Synthetic fitness waitlist offer')
  RETURNING id INTO v_opportunity_f;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  v_offer_f := public.owner_create_availability_offer(v_request_f,v_opportunity_f,v_token_f,NULL,v_session_f,'2027-01-12','10:00','11:00',clock_timestamp()+interval '48 hours');
  RESET ROLE;
  v_accept := public.public_accept_availability_offer(v_token_f);
  IF v_accept<> 'ACCEPTED' THEN RAISE EXCEPTION 'Fitness offer acceptance failed: %',v_accept; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.availability_offers WHERE id=v_offer_f AND accepted_registration_id IS NOT NULL AND accepted_appointment_id IS NULL) THEN RAISE EXCEPTION 'Fitness registration ID association failed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM phase2_private.trainer_registration_tokens t JOIN public.trainer_registrations r ON r.id=t.registration_id JOIN public.availability_offers o ON o.accepted_registration_id=r.id WHERE o.id=v_offer_f AND t.token_hash=v_token_f) THEN RAISE EXCEPTION 'Fitness registration management token missing'; END IF;
  v_fill_result := public.trainer_book_session('fixture-business-a',v_session_f,'FITNESS CAPACITY FILL','+972500000042',repeat('2',64));
  IF v_fill_result<> 'BOOKED' THEN RAISE EXCEPTION 'Fitness capacity fill registration failed: %',v_fill_result; END IF;
  v_request_full := public.growth_capture_request_with_offer_consent('fixture-business-a',NULL,v_session_f,'FITNESS FULL','+972500000046','{2027-01-12}'::date[],'10:00','11:00','phone',v_token_full,true,true);
  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,session_id,opportunity_date,opportunity_start,opportunity_end,explanation)
  VALUES(gen_random_uuid(),v_profile_a,'low_occupancy',v_session_f,'2027-01-12','10:00','11:00','Synthetic full fitness offer')
  RETURNING id INTO v_opportunity_full;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  v_offer_full := public.owner_create_availability_offer(v_request_full,v_opportunity_full,v_token_full,NULL,v_session_f,'2027-01-12','10:00','11:00',clock_timestamp()+interval '48 hours');
  RESET ROLE;
  IF public.public_accept_availability_offer(v_token_full) NOT IN ('SESSION_FULL','SLOT_CONFLICT') THEN RAISE EXCEPTION 'Fitness capacity was not enforced'; END IF;
  IF public.trainer_cancel_registration(v_token_f,'Synthetic waitlist cancellation')<> 'CANCELLED' THEN RAISE EXCEPTION 'Fitness registration management token failed'; END IF;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_b::text,true);
  SELECT count(*) INTO v_visible FROM public.owner_waitlist_list(NULL,100) WHERE request_id=v_request_a;
  RESET ROLE;
  IF v_visible<>0 THEN RAISE EXCEPTION 'Cross-tenant waitlist visibility failed'; END IF;

  v_request_expired := public.growth_capture_request_with_offer_consent('fixture-business-a',v_service_a,NULL,'EXPIRED WAITLIST','+972500000044','{2027-01-13}'::date[],'12:00','12:30','phone',v_token_expired,true,true);
  INSERT INTO public.smart_fill_opportunities(id,profile_id,opportunity_type,service_id,opportunity_date,opportunity_start,opportunity_end,explanation)
  VALUES(gen_random_uuid(),v_profile_a,'cancelled_slot',v_service_a,'2027-01-13','12:00','12:30','Synthetic expired offer')
  RETURNING id INTO v_opportunity_expired;
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',v_profile_a::text,true);
  v_offer_expired := public.owner_create_availability_offer(v_request_expired,v_opportunity_expired,v_token_expired,v_service_a,NULL,'2027-01-13','12:00','12:30',clock_timestamp()+interval '48 hours');
  RESET ROLE;
  UPDATE public.availability_offers SET expires_at=clock_timestamp()-interval '1 minute',updated_at=clock_timestamp() WHERE id=v_offer_expired;
  IF EXISTS (SELECT 1 FROM public.public_validate_availability_offer(v_token_expired)) THEN RAISE EXCEPTION 'Expired availability offer remained publicly visible'; END IF;
  IF public.public_accept_availability_offer(v_token_expired)<> 'EXPIRED_OFFER' THEN RAISE EXCEPTION 'Expired availability offer handling failed'; END IF;

  UPDATE phase2_private.pilot_control SET writes_enabled=false WHERE singleton=true;
  BEGIN
    PERFORM public.growth_capture_request_with_offer_consent('fixture-business-a',v_service_a,NULL,'PILOT CLOSED','+972500000043','{}'::date[],NULL,NULL,'phone',repeat('6',64),true,true);
  EXCEPTION WHEN SQLSTATE '55000' THEN
    v_pilot_blocked := true;
  END;
  IF NOT v_pilot_blocked THEN RAISE EXCEPTION 'Pilot-write gate allowed waitlist capture'; END IF;
  UPDATE phase2_private.pilot_control SET writes_enabled=true WHERE singleton=true;

  RAISE NOTICE 'WAITLIST_PASS_barber_beauty_wellness_fitness_consent_withdrawal_tokens_conflict_capacity_pilot';
END;
$block$;

ROLLBACK;
