-- Assertions after the future Phase 2B migration and fixture load.
-- These are test specifications bound to docs/phase-2b/README.md, not yet run.

DO $phase2b_schema_assertions$
DECLARE
  definition text;
  nullable_flag text;
BEGIN
  IF to_regclass('public.customers') IS NULL THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: public.customers is missing';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.customers'::regclass) THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: customer RLS is disabled';
  END IF;
  IF NOT has_table_privilege('authenticated','public.customers','SELECT')
     OR has_table_privilege('authenticated','public.customers','INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('authenticated','public.customers','INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: owners must have scoped customer SELECT only';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO definition
  FROM pg_constraint
  WHERE conrelid='public.customers'::regclass
    AND conname='customers_profile_id_normalized_phone_key';
  IF definition IS NULL OR definition NOT ILIKE '%(profile_id, normalized_phone)%' THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: tenant-scoped customer uniqueness is missing';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid='public.customers'::regclass AND c.contype='u'
      AND pg_get_constraintdef(c.oid) ILIKE '%UNIQUE (normalized_phone)%'
  ) THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: global phone uniqueness must not exist';
  END IF;
  SELECT is_nullable INTO nullable_flag
  FROM information_schema.columns
  WHERE table_schema='public' AND table_name='appointments' AND column_name='customer_id';
  IF nullable_flag IS DISTINCT FROM 'YES' THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: historical customer_id must remain nullable';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid='public.appointments'::regclass
      AND c.conname='appointments_profile_customer_fkey'
      AND c.contype='f' AND c.confdeltype='r'
  ) THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: restrictive business-scoped customer FK is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conrelid='public.services'::regclass
                   AND conname='services_price_finite_nonnegative')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint
                    WHERE conrelid='public.appointments'::regclass
                      AND conname='appointments_price_snapshot_nonnegative') THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: finite/nonnegative price constraints are missing';
  END IF;
  IF (SELECT count(*) FROM public.customers
      WHERE id::text LIKE 'c0000000-0000-4000-8000-%') <> 24 THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: expected 24 synthetic customer records';
  END IF;
  IF (SELECT count(*) FROM public.appointments
      WHERE id::text LIKE 'f2b2%'
        AND (customer_id IS NULL OR profile_id IS DISTINCT FROM
             (SELECT profile_id FROM public.customers WHERE id=customer_id))) <> 0 THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: fixture appointment/customer tenant mismatch';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.customers a JOIN public.customers b
      ON a.normalized_phone=b.normalized_phone
     AND a.profile_id<>b.profile_id AND a.id<>b.id
    WHERE a.id='c0000000-0000-4000-8000-000000000001'
      AND b.id='c0000000-0000-4000-8000-000000000015'
      AND a.normalized_phone='+972500000001'
  ) THEN
    RAISE EXCEPTION 'Phase 2B assertion failed: cross-business same-phone fixture is missing';
  END IF;
END;
$phase2b_schema_assertions$;

-- Invalid service and booking-price values must reject; no normalization or
-- historical repair is performed. Every attempted change is isolated to this
-- assertion subtransaction and is rolled back by the exception block.
DO $invalid_price_assertions$
DECLARE
  bad_price numeric;
  rejected boolean;
BEGIN
  FOREACH bad_price IN ARRAY ARRAY[
    -1::numeric,
    'NaN'::numeric,
    'Infinity'::numeric,
    '-Infinity'::numeric
  ] LOOP
    rejected := false;
    BEGIN
      UPDATE public.services SET price=bad_price
      WHERE id='b0000000-0000-4000-8000-000000000001';
    EXCEPTION WHEN check_violation THEN
      rejected := true;
    END;
    IF NOT rejected THEN
      RAISE EXCEPTION 'Phase 2B price assertion failed: services accepted invalid value %', bad_price;
    END IF;

    rejected := false;
    BEGIN
      UPDATE public.appointments SET price_snapshot=bad_price
      WHERE id='f2b20000-0000-4000-8000-000000000001';
    EXCEPTION WHEN check_violation THEN
      rejected := true;
    END;
    IF NOT rejected THEN
      RAISE EXCEPTION 'Phase 2B price assertion failed: appointment accepted invalid snapshot %', bad_price;
    END IF;
  END LOOP;
END;
$invalid_price_assertions$;

DO $public_result_shape$
DECLARE
  catalog_result text := pg_get_function_result('public.public_booking_catalog(text)'::regprocedure);
  slots_result text := pg_get_function_result('public.public_available_slots(text,uuid,date)'::regprocedure);
BEGIN
  IF catalog_result IS DISTINCT FROM
    'TABLE(business_name text, address text, gallery_urls text[], service_id uuid, service_name text, duration_minutes integer, price numeric, city text, customer_information text, cancellation_notice_hours integer)' THEN
    RAISE EXCEPTION 'Phase 2B privacy assertion failed: public_booking_catalog differs from its allowlisted public fields';
  END IF;
  IF slots_result IS DISTINCT FROM
    'TABLE(start_at timestamp with time zone, local_label text)' THEN
    RAISE EXCEPTION 'Phase 2B privacy assertion failed: public_available_slots differs from its allowlisted public fields';
  END IF;
END;
$public_result_shape$;

-- Opening-anchored availability grid for every allowed interval. Settings are
-- changed only inside this synthetic transaction and rolled back immediately.
BEGIN;
DO $slot_interval_matrix$
DECLARE
  interval_minutes integer;
  test_date date := current_date + 400;
  first_start timestamptz;
  second_start timestamptz;
  first_local_label text;
BEGIN
  FOREACH interval_minutes IN ARRAY ARRAY[10,15,20,30] LOOP
    UPDATE public.profiles
    SET slot_interval_minutes=interval_minutes
    WHERE id='a0000000-0000-4000-8000-000000000001';

    SELECT first_slot.start_at, first_slot.local_label
    INTO first_start, first_local_label
    FROM public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      test_date
    ) AS first_slot
    ORDER BY first_slot.start_at
    LIMIT 1;
    SELECT second_slot.start_at INTO second_start
    FROM public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      test_date
    ) AS second_slot
    ORDER BY second_slot.start_at
    OFFSET 1 LIMIT 1;

    IF first_start IS NULL OR second_start IS NULL OR first_local_label <> '08:00'
       OR extract(epoch FROM (second_start-first_start)) <> interval_minutes*60 THEN
      RAISE EXCEPTION 'Phase 2B slot-grid assertion failed for interval %', interval_minutes;
    END IF;
  END LOOP;
END;
$slot_interval_matrix$;
ROLLBACK;

-- Check owner scope under RLS; A01 and B01 share a phone but not an owner.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
DO $owner_a_customer_scope$
BEGIN
  IF (SELECT count(*) FROM public.customers) <> 20 THEN
    RAISE EXCEPTION 'Phase 2B RLS assertion failed: owner A customer count leaked or is incomplete';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customers
             WHERE id='c0000000-0000-4000-8000-000000000015') THEN
    RAISE EXCEPTION 'Phase 2B RLS assertion failed: owner A can see owner B same-phone record';
  END IF;
  BEGIN
    UPDATE public.customers SET name='SYNTHETIC CROSS TENANT MUTATION'
    WHERE id='c0000000-0000-4000-8000-000000000015';
    IF FOUND THEN
      RAISE EXCEPTION 'Phase 2B RLS assertion failed: owner A mutated owner B customer';
    END IF;
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END;
$owner_a_customer_scope$;
ROLLBACK;

-- Anonymous callers must not enumerate customer or appointment tables.
BEGIN;
SET LOCAL ROLE anon;
DO $anon_private_tables$
BEGIN
  BEGIN
    PERFORM 1 FROM public.customers;
    RAISE EXCEPTION 'Phase 2B security assertion failed: anon customer SELECT unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM 1 FROM public.appointments;
    RAISE EXCEPTION 'Phase 2B security assertion failed: anon appointment SELECT unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF has_table_privilege('anon','public.customers','INSERT')
     OR has_table_privilege('anon','public.customers','UPDATE')
     OR has_table_privilege('anon','public.appointments','INSERT') THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: anonymous direct DML is granted';
  END IF;
  IF has_table_privilege('service_role','public.appointments','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
     OR has_any_column_privilege('service_role','public.appointments','SELECT,INSERT,UPDATE,REFERENCES') THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: service_role retains direct appointment access';
  END IF;
END;
$anon_private_tables$;
ROLLBACK;

-- Public clients may read safe catalog/slots but cannot execute the customer
-- resolver or create primitive directly; only the trusted server role can.
DO $function_grants$
BEGIN
    IF has_function_privilege('anon','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE')
      OR has_function_privilege('authenticated','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: direct booking primitive is client-callable';
  END IF;
  IF NOT has_function_privilege('booking_api','public.booking_create(text,uuid,date,time without time zone,text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: trusted booking role cannot execute booking primitive';
  END IF;
  IF has_function_privilege('anon','public.customer_appointment_management(text)','EXECUTE')
     OR has_function_privilege('authenticated','public.customer_appointment_management(text)','EXECUTE')
     OR NOT has_function_privilege('booking_api','public.customer_appointment_management(text)','EXECUTE')
     OR has_function_privilege('anon','public.customer_cancel_appointment(text,text)','EXECUTE')
     OR has_function_privilege('authenticated','public.customer_cancel_appointment(text,text)','EXECUTE')
     OR NOT has_function_privilege('booking_api','public.customer_cancel_appointment(text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: customer cancellation RPCs are not server-only';
  END IF;
  IF to_regprocedure('public.customer_lookup(text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: a standalone customer lookup API exists';
  END IF;
  IF NOT has_function_privilege(
       'booking_executor', 'phase2_private.current_auth_uid()', 'EXECUTE')
     OR has_function_privilege(
       'anon', 'phase2_private.current_auth_uid()', 'EXECUTE')
     OR has_function_privilege(
       'authenticated', 'phase2_private.current_auth_uid()', 'EXECUTE')
     OR has_function_privilege(
       'booking_api', 'phase2_private.current_auth_uid()', 'EXECUTE')
     OR has_function_privilege(
       'service_role', 'phase2_private.current_auth_uid()', 'EXECUTE')
     OR has_schema_privilege('booking_executor', 'auth', 'USAGE')
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc AS helper
       WHERE helper.oid = 'phase2_private.current_auth_uid()'::regprocedure
         AND helper.proowner = 'postgres'::regrole
         AND helper.prosecdef
         AND helper.proconfig @> ARRAY['search_path=pg_catalog']
     ) THEN
    RAISE EXCEPTION 'Phase 2B security assertion failed: Auth subject helper boundary is invalid';
  END IF;
END;
$function_grants$;

BEGIN;
SET LOCAL ROLE booking_api;
DO $booking_rate_limit_assertion$
DECLARE
  attempt integer;
  result_code text;
BEGIN
  FOR attempt IN 1..5 LOOP
    result_code := public.consume_booking_rate_limit(repeat('f',64));
    IF result_code <> 'ALLOWED' THEN
      RAISE EXCEPTION 'Phase 2B rate-limit assertion failed: allowed attempt % returned %', attempt, result_code;
    END IF;
  END LOOP;
  result_code := public.consume_booking_rate_limit(repeat('f',64));
  IF result_code <> 'RATE_LIMITED' THEN
    RAISE EXCEPTION 'Phase 2B rate-limit assertion failed: sixth attempt returned %', result_code;
  END IF;
END;
$booking_rate_limit_assertion$;
ROLLBACK;

-- Authenticated owners can create for their own business through the shared
-- authoritative insertion primitive; roll back the synthetic probe afterward.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
DO $owner_create_assertion$
DECLARE
  day_offset integer;
  local_date date;
  available_slot record;
  result_code text;
BEGIN
  FOR day_offset IN 1..14 LOOP
    local_date := current_date + day_offset;
    SELECT slot.start_at, slot.local_label
    INTO available_slot
    FROM public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      local_date
    ) AS slot
    ORDER BY slot.start_at
    LIMIT 1;
    IF available_slot.start_at IS NOT NULL THEN EXIT; END IF;
  END LOOP;
  IF available_slot.start_at IS NULL THEN
    RAISE EXCEPTION 'Phase 2B owner booking assertion failed: no available fixture slot';
  END IF;

  result_code := public.owner_create_appointment(
    'b0000000-0000-4000-8000-000000000001'::uuid,
    local_date,
    available_slot.local_label::time,
    'SYNTHETIC OWNER BOOKING',
    '+972500000001',
    repeat('a',64)
  );
  IF result_code <> 'BOOKED' THEN
    RAISE EXCEPTION 'Phase 2B owner booking assertion failed: expected BOOKED, got %', result_code;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.appointments
    WHERE profile_id='a0000000-0000-4000-8000-000000000001'
      AND service_id='b0000000-0000-4000-8000-000000000001'
      AND customer_id='c0000000-0000-4000-8000-000000000001'
      AND customer_name='SYNTHETIC OWNER BOOKING'
      AND customer_phone='+972500000001'
      AND price_snapshot=120
      AND duration_minutes_snapshot=30
      AND status='scheduled'
      AND start_time=available_slot.start_at
  ) THEN
    RAISE EXCEPTION 'Phase 2B owner booking assertion failed: customer/service snapshots are incorrect';
  END IF;
END;
$owner_create_assertion$;
RESET ROLE;
DO $owner_token_hash_assertion$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM phase2_private.appointment_cancellation_tokens AS token
    JOIN public.appointments AS appointment ON appointment.id=token.appointment_id
    WHERE token.token_hash=repeat('a',64)
      AND appointment.customer_name='SYNTHETIC OWNER BOOKING'
  ) THEN
    RAISE EXCEPTION 'Phase 2B owner booking assertion failed: cancellation token hash was not stored';
  END IF;
END;
$owner_token_hash_assertion$;
ROLLBACK;

-- Owner status transitions are scoped to the authenticated tenant and terminal.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
DO $owner_transition_states$
DECLARE
  result_code text;
BEGIN
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000001'::uuid, 'completed');
  IF result_code <> 'UPDATED' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: scheduled to completed returned %', result_code;
  END IF;
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000003'::uuid, 'no_show');
  IF result_code <> 'UPDATED' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: scheduled to no_show returned %', result_code;
  END IF;
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000004'::uuid, 'cancelled');
  IF result_code <> 'UPDATED' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: scheduled to cancelled returned %', result_code;
  END IF;

  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000001'::uuid, 'cancelled');
  IF result_code <> 'INVALID_STATUS_TRANSITION' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: completed re-transition returned %', result_code;
  END IF;
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000003'::uuid, 'completed');
  IF result_code <> 'INVALID_STATUS_TRANSITION' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: no_show re-transition returned %', result_code;
  END IF;
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000004'::uuid, 'completed');
  IF result_code <> 'INVALID_STATUS_TRANSITION' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: cancelled re-transition returned %', result_code;
  END IF;
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000007'::uuid, 'scheduled');
  IF result_code <> 'INVALID_STATUS_TRANSITION' THEN
    RAISE EXCEPTION 'Owner transition assertion failed: reactivation attempt returned %', result_code;
  END IF;
END;
$owner_transition_states$;

SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
DO $owner_b_cross_tenant_mutations$
DECLARE
  result_code text;
BEGIN
  result_code := public.owner_transition_appointment(
    'f2b20001-0000-4000-8000-000000000005'::uuid, 'cancelled');
  IF result_code <> 'UNAUTHORIZED' THEN
    RAISE EXCEPTION 'Cross-tenant transition assertion failed: owner B received %', result_code;
  END IF;
  result_code := public.owner_reschedule_appointment(
    'f2b20001-0000-4000-8000-000000000005'::uuid,
    'b0000000-0000-4000-8000-000000000011'::uuid,
    CURRENT_DATE + 1,
    TIME '08:00'
  );
  IF result_code <> 'UNAUTHORIZED' THEN
    RAISE EXCEPTION 'Cross-tenant reschedule assertion failed: owner B received %', result_code;
  END IF;
END;
$owner_b_cross_tenant_mutations$;

SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
DO $owner_a_cross_tenant_reschedule$
DECLARE
  result_code text;
BEGIN
  result_code := public.owner_reschedule_appointment(
    'f2b20001-0000-4000-8000-000000000006'::uuid,
    'b0000000-0000-4000-8000-000000000001'::uuid,
    CURRENT_DATE + 1,
    TIME '08:00'
  );
  IF result_code <> 'UNAUTHORIZED' THEN
    RAISE EXCEPTION 'Cross-tenant reschedule assertion failed: owner A received %', result_code;
  END IF;
END;
$owner_a_cross_tenant_reschedule$;
RESET ROLE;

DO $owner_transition_persistence$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id='f2b20001-0000-4000-8000-000000000001'
      AND status='completed' AND cancelled_at IS NULL AND cancelled_by IS NULL
  ) OR NOT EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id='f2b20001-0000-4000-8000-000000000003'
      AND status='no_show' AND cancelled_at IS NULL AND cancelled_by IS NULL
  ) OR NOT EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id='f2b20001-0000-4000-8000-000000000004'
      AND status='cancelled' AND cancelled_at IS NOT NULL AND cancelled_by='owner'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id='f2b20001-0000-4000-8000-000000000005'
      AND status='scheduled'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id='f2b20001-0000-4000-8000-000000000006'
      AND status='scheduled'
  ) THEN
    RAISE EXCEPTION 'Owner transition assertion failed: persisted state or cross-tenant failure changed rows';
  END IF;
END;
$owner_transition_persistence$;
ROLLBACK;

-- Customer cancellation is a token capability. Verify the configurable cutoff,
-- retained appointment/audit fields, and immediate capacity release.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
DO $cancellation_fixture$
DECLARE
  day_offset integer;
  local_date date;
  available_slot record;
  result_code text;
BEGIN
  UPDATE public.profiles SET cancellation_notice_hours=720
  WHERE id='a0000000-0000-4000-8000-000000000001';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: owner could not update the cutoff setting';
  END IF;

  FOR day_offset IN 1..14 LOOP
    local_date := current_date + day_offset;
    SELECT slot.start_at, slot.local_label
    INTO available_slot
    FROM public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      local_date
    ) AS slot
    ORDER BY slot.start_at
    LIMIT 1;
    IF available_slot.start_at IS NOT NULL THEN EXIT; END IF;
  END LOOP;
  IF available_slot.start_at IS NULL THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: no available fixture slot';
  END IF;

  result_code := public.owner_create_appointment(
    'b0000000-0000-4000-8000-000000000001'::uuid,
    local_date,
    available_slot.local_label::time,
    'SYNTHETIC CANCELLATION CUSTOMER',
    '+972500000001',
    repeat('d',64)
  );
  IF result_code <> 'BOOKED' THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: tokenized owner booking returned %', result_code;
  END IF;
END;
$cancellation_fixture$;
RESET ROLE;

DO $customer_cancellation_assertion$
DECLARE
  cancellation_result text;
  management_row record;
BEGIN
  SELECT * INTO management_row
  FROM public.customer_appointment_management(repeat('d',64));
  IF management_row.status IS DISTINCT FROM 'scheduled'
     OR management_row.can_cancel
     OR management_row.cancellation_notice_hours <> 720 THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: token summary/cutoff is incorrect';
  END IF;

  cancellation_result := public.customer_cancel_appointment(repeat('d',64), 'SYNTHETIC CUSTOMER REASON');
  IF cancellation_result <> 'CANCELLATION_WINDOW_CLOSED' THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: expected cutoff rejection, got %', cancellation_result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.appointments
                 WHERE customer_name='SYNTHETIC CANCELLATION CUSTOMER' AND status='scheduled'
                   AND cancelled_at IS NULL AND cancelled_by IS NULL) THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: cutoff rejection changed the appointment';
  END IF;

  UPDATE public.profiles SET cancellation_notice_hours=0
  WHERE id='a0000000-0000-4000-8000-000000000001';
  cancellation_result := public.customer_cancel_appointment(repeat('d',64), 'SYNTHETIC CUSTOMER REASON');
  IF cancellation_result <> 'CANCELLED' THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: expected cancellation, got %', cancellation_result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.appointments
                 WHERE customer_name='SYNTHETIC CANCELLATION CUSTOMER'
                   AND status='cancelled' AND cancelled_by='customer'
                   AND cancelled_at IS NOT NULL
                   AND cancellation_reason='SYNTHETIC CUSTOMER REASON') THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: cancellation audit fields are missing';
  END IF;
  IF public.customer_cancel_appointment(repeat('d',64), NULL) <> 'CANCELLATION_UNAVAILABLE' THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: cancelled token remained reusable';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      (management_row.start_time AT TIME ZONE 'Asia/Jerusalem')::date
    ) AS slot
    WHERE slot.start_at=management_row.start_time
  ) THEN
    RAISE EXCEPTION 'Phase 2B cancellation assertion failed: cancellation did not release its slot';
  END IF;
END;
$customer_cancellation_assertion$;
ROLLBACK;

-- Repeated same-business contact resolution through the trusted booking
-- primitive. The existing customer name must not be overwritten, while each
-- appointment keeps the name supplied for that booking. Roll the entire probe
-- back so this test leaves fixture cardinality unchanged.
BEGIN;
DO $repeat_contact_booking$
DECLARE
  first_start timestamptz;
  second_start timestamptz;
  candidate_date date;
  day_offset integer;
  customer_rows integer;
BEGIN
  FOR day_offset IN 1..14 LOOP
    candidate_date := current_date + day_offset;
    SELECT first_slot.start_at, second_slot.start_at
    INTO first_start, second_start
    FROM public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      candidate_date
    ) AS first_slot
    JOIN public.public_available_slots(
      'fixture-business-a',
      'b0000000-0000-4000-8000-000000000001'::uuid,
      candidate_date
    ) AS second_slot
      ON second_slot.start_at=first_slot.start_at + interval '30 minutes'
    ORDER BY first_slot.start_at
    LIMIT 1;
    IF first_start IS NOT NULL THEN EXIT; END IF;
  END LOOP;
  IF first_start IS NULL THEN
    RAISE EXCEPTION 'Phase 2B customer assertion failed: no future synthetic slot was returned';
  END IF;
  PERFORM public.booking_create(
    'fixture-business-a',
    'b0000000-0000-4000-8000-000000000001'::uuid,
    (first_start AT TIME ZONE 'Asia/Jerusalem')::date,
    (first_start AT TIME ZONE 'Asia/Jerusalem')::time,
    'SYNTHETIC BOOKING SNAPSHOT ONE',
    '+972500000001',
    repeat('b',64)
  );
  PERFORM public.booking_create(
    'fixture-business-a',
    'b0000000-0000-4000-8000-000000000001'::uuid,
    (second_start AT TIME ZONE 'Asia/Jerusalem')::date,
    (second_start AT TIME ZONE 'Asia/Jerusalem')::time,
    'SYNTHETIC BOOKING SNAPSHOT TWO',
    '+972500000001',
    repeat('c',64)
  );

  SELECT count(*) INTO customer_rows FROM public.customers
  WHERE profile_id='a0000000-0000-4000-8000-000000000001'
    AND normalized_phone='+972500000001';
  IF customer_rows <> 1 THEN
    RAISE EXCEPTION 'Phase 2B customer assertion failed: repeat phone created a duplicate business contact';
  END IF;
  IF (SELECT name FROM public.customers
      WHERE profile_id='a0000000-0000-4000-8000-000000000001'
        AND normalized_phone='+972500000001') <> 'SYNTHETIC CUSTOMER A01' THEN
    RAISE EXCEPTION 'Phase 2B customer assertion failed: anonymous repeat booking overwrote canonical name';
  END IF;
  IF (SELECT count(*) FROM public.appointments
      WHERE start_time IN (first_start,second_start)
        AND customer_id='c0000000-0000-4000-8000-000000000001'
        AND customer_phone='+972500000001'
        AND price_snapshot=120
        AND duration_minutes_snapshot=30
        AND status='scheduled'
        AND customer_name IN ('SYNTHETIC BOOKING SNAPSHOT ONE','SYNTHETIC BOOKING SNAPSHOT TWO')) <> 2 THEN
    RAISE EXCEPTION 'Phase 2B customer assertion failed: booking snapshots or authoritative service snapshots are incorrect';
  END IF;
END;
$repeat_contact_booking$;
ROLLBACK;

-- Snapshot immutability: updating canonical customer name must not rewrite
-- historical appointment snapshots. This transaction always rolls back.
BEGIN;
CREATE TEMP TABLE phase2b_snapshot_before ON COMMIT DROP AS
SELECT id, customer_name, customer_phone FROM public.appointments
WHERE customer_id='c0000000-0000-4000-8000-000000000001';
UPDATE public.customers SET name='SYNTHETIC RENAMED CONTACT'
WHERE id='c0000000-0000-4000-8000-000000000001';
DO $snapshot_assertion$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.appointments a
    JOIN phase2b_snapshot_before b USING (id)
    WHERE a.customer_name IS DISTINCT FROM b.customer_name
       OR a.customer_phone IS DISTINCT FROM b.customer_phone
  ) THEN
    RAISE EXCEPTION 'Phase 2B snapshot assertion failed: customer edit rewrote booking snapshots';
  END IF;
END;
$snapshot_assertion$;
ROLLBACK;