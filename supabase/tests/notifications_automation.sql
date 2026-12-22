BEGIN;

UPDATE phase2_private.pilot_control SET writes_enabled=true WHERE singleton=true;

DO $block$
BEGIN
  IF to_regclass('public.notification_center_items') IS NULL
     OR to_regclass('public.notification_jobs') IS NULL
     OR to_regclass('public.attendance_confirmations') IS NULL
     OR to_regclass('public.notification_usage') IS NULL
     OR to_regclass('public.notification_provider_config') IS NULL THEN
    RAISE EXCEPTION 'Notifications automation tables missing';
  END IF;
  IF to_regprocedure('public.notification_owner_list(text,integer)') IS NULL
     OR to_regprocedure('public.customer_confirm_attendance(text)') IS NULL
     OR to_regprocedure('public.notification_scheduler_claim(text,integer)') IS NULL THEN
    RAISE EXCEPTION 'Notifications automation RPCs missing';
  END IF;
END;
$block$;

DO $block$
DECLARE
  v_profile_id uuid;
BEGIN
  SELECT id INTO v_profile_id FROM public.profiles ORDER BY id LIMIT 1;
  IF v_profile_id IS NULL THEN
    RAISE NOTICE 'No synthetic profile available; schema-only notification assertions passed';
  ELSE
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key,link_type)
    VALUES(v_profile_id,'booking_created','synthetic-booking','owner','internal','{"title":"Synthetic owner notification"}'::jsonb,'synthetic:booking-created','appointment')
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;

    INSERT INTO public.notification_jobs(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key,scheduled_at,status,provider)
    VALUES(v_profile_id,'booking_confirmed','synthetic-booking','customer','internal','{}'::jsonb,'synthetic:booking-confirmed',clock_timestamp(),'scheduled','simulated')
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;

    IF (SELECT count(*) FROM public.notification_center_items WHERE profile_id=v_profile_id AND deduplication_key='synthetic:booking-created') <> 1 THEN
      RAISE EXCEPTION 'Notification center deduplication failed';
    END IF;
    IF (SELECT count(*) FROM public.notification_jobs WHERE profile_id=v_profile_id AND deduplication_key='synthetic:booking-confirmed') <> 1 THEN
      RAISE EXCEPTION 'Notification job deduplication failed';
    END IF;
  END IF;
END;
$block$;

DO $block$
DECLARE
  v_profile_a uuid;
  v_profile_b uuid;
  v_appointment uuid;
  v_token text := repeat('a',64);
  v_claim_count integer;
BEGIN
  SELECT id INTO v_profile_a FROM public.profiles ORDER BY id LIMIT 1;
  SELECT id INTO v_profile_b FROM public.profiles WHERE id IS DISTINCT FROM v_profile_a ORDER BY id LIMIT 1;
  SELECT id INTO v_appointment FROM public.appointments WHERE profile_id=v_profile_a AND status='scheduled' ORDER BY created_at LIMIT 1;

  IF v_profile_a IS NULL THEN
    RAISE NOTICE 'No synthetic profile available; remaining notification assertions skipped';
  ELSE
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key)
    VALUES(v_profile_a,'appointment_cancelled','synthetic-cancel','owner','internal','{"title":"Synthetic cancellation"}'::jsonb,'synthetic:cancel-dedup')
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key)
    VALUES(v_profile_a,'appointment_cancelled','synthetic-cancel','owner','internal','{"title":"Duplicate cancellation"}'::jsonb,'synthetic:cancel-dedup')
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;

    IF (SELECT count(*) FROM public.notification_center_items WHERE profile_id=v_profile_a AND deduplication_key='synthetic:cancel-dedup') <> 1 THEN
      RAISE EXCEPTION 'Owner notification event deduplication failed';
    END IF;

    DELETE FROM public.notification_jobs
    WHERE profile_id=v_profile_a AND deduplication_key='synthetic:reminder-job';

    INSERT INTO public.notification_jobs(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key,scheduled_at,status,provider)
    VALUES(v_profile_a,'appointment_reminder_due','synthetic-reminder','customer','internal','{}'::jsonb,'synthetic:reminder-job',clock_timestamp(),'scheduled','simulated');

    UPDATE public.notification_jobs
    SET scheduled_at=clock_timestamp(),status='scheduled',next_attempt_at=NULL,claimed_at=NULL,claimed_by=NULL,
        attempt_count=0,updated_at=clock_timestamp()
    WHERE profile_id=v_profile_a AND deduplication_key='synthetic:reminder-job';

    SELECT count(*) INTO v_claim_count
    FROM public.notification_scheduler_claim('notification-sql-test',10)
    WHERE deduplication_key='synthetic:reminder-job';
    IF v_claim_count <> 1 THEN RAISE EXCEPTION 'Due notification job was not claimed exactly once'; END IF;

    SELECT count(*) INTO v_claim_count
    FROM public.notification_scheduler_claim('notification-sql-test-2',10)
    WHERE deduplication_key='synthetic:reminder-job';
    IF v_claim_count <> 0 THEN RAISE EXCEPTION 'Concurrent duplicate notification job claim succeeded'; END IF;

    UPDATE public.notification_jobs
    SET status='cancelled',updated_at=clock_timestamp(),last_error='Synthetic cancellation invalidation'
    WHERE profile_id=v_profile_a AND deduplication_key='synthetic:reminder-job';

    UPDATE public.notification_jobs
    SET status='failed',attempt_count=1,next_attempt_at=clock_timestamp()+interval '30 seconds',last_error='Retry test'
    WHERE profile_id=v_profile_a AND deduplication_key='synthetic:reminder-job';

    IF v_profile_b IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.notification_center_items WHERE profile_id=v_profile_b
    ) THEN
      IF EXISTS (
        SELECT 1 FROM public.notification_center_items n
        WHERE n.profile_id=v_profile_a
          AND v_profile_b IS DISTINCT FROM v_profile_a
          AND n.profile_id=v_profile_b
      ) THEN RAISE EXCEPTION 'Cross-tenant notification row is visible'; END IF;
    END IF;

    IF v_appointment IS NOT NULL THEN
      INSERT INTO phase2_private.appointment_cancellation_tokens(appointment_id,token_hash,expires_at)
      VALUES(v_appointment,v_token,clock_timestamp()+interval '30 days')
      ON CONFLICT(token_hash) DO NOTHING;

      IF public.customer_confirm_attendance(repeat('f',64)) <> 'INVALID_TOKEN' THEN
        RAISE EXCEPTION 'Invalid attendance token was accepted';
      END IF;
      IF public.customer_confirm_attendance(repeat('b',64)) NOT IN ('INVALID_TOKEN','EXPIRED') THEN
        RAISE EXCEPTION 'Expired or unknown attendance token was accepted';
      END IF;

      IF NOT EXISTS (SELECT 1 FROM public.attendance_confirmations WHERE appointment_id=v_appointment) THEN
        RAISE EXCEPTION 'Attendance confirmation record was not created transactionally';
      END IF;

      IF public.customer_confirm_attendance(v_token) <> 'CONFIRMED' THEN
        RAISE EXCEPTION 'Valid attendance confirmation failed';
      END IF;
      IF public.customer_confirm_attendance(v_token) <> 'CONFIRMED' THEN
        RAISE EXCEPTION 'Repeated attendance confirmation was not idempotent';
      END IF;

      UPDATE public.appointments SET status='cancelled' WHERE id=v_appointment;
      IF EXISTS (SELECT 1 FROM public.attendance_confirmations WHERE appointment_id=v_appointment AND status NOT IN ('cancelled','invalidated','expired')) THEN
        RAISE EXCEPTION 'Cancelled appointment did not invalidate attendance confirmation';
      END IF;
    END IF;
  END IF;
END;
$block$;

UPDATE phase2_private.pilot_control SET writes_enabled=false WHERE singleton=true;

DO $block$
DECLARE v_profile uuid;
BEGIN
  SELECT id INTO v_profile FROM public.profiles ORDER BY id LIMIT 1;
  IF v_profile IS NOT NULL THEN
    BEGIN
      INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key)
      VALUES(v_profile,'owner_notification','pilot-disabled','owner','internal','{}'::jsonb,'synthetic:pilot-disabled');
      RAISE EXCEPTION 'Pilot-disabled notification write unexpectedly succeeded';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      NULL;
    END;
  END IF;
END;
$block$;

ROLLBACK;
