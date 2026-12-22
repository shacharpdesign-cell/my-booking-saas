BEGIN;

UPDATE phase2_private.pilot_control SET writes_enabled=true WHERE singleton=true;

DO $block$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='notification_center_items'
      AND column_name='operational_status'
  ) THEN RAISE EXCEPTION 'notification operational_status column missing'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='notification_center_items'
      AND column_name='priority'
  ) THEN RAISE EXCEPTION 'notification priority column missing'; END IF;

  IF to_regprocedure('public.notification_owner_list_advanced(text,text,boolean,text,text,timestamptz,timestamptz,integer)') IS NULL
     OR to_regprocedure('public.notification_owner_resolve(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'notification operational RPCs missing';
  END IF;
END;
$block$;

DO $block$
DECLARE v_profile uuid;
DECLARE v_id uuid;
DECLARE v_status text;
BEGIN
  SELECT id INTO v_profile FROM public.profiles ORDER BY id LIMIT 1;
  IF v_profile IS NULL THEN
    RAISE NOTICE 'No synthetic profile available; schema-only operational notification assertions passed';
  ELSE
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,channel,payload,deduplication_key,link_type,priority,operational_status)
    VALUES(v_profile,'booking_created','operational-test','owner','internal','{"title":"Operational test"}'::jsonb,'synthetic:operational-status-test','appointment','high','open')
    ON CONFLICT(profile_id,deduplication_key) DO UPDATE
      SET priority='high',operational_status='open',resolved_at=NULL,resolution_type=NULL
    RETURNING id INTO v_id;

    SELECT operational_status INTO v_status FROM public.notification_center_items WHERE id=v_id;
    IF v_status <> 'open' THEN RAISE EXCEPTION 'Operational status was not initialized as open'; END IF;

    UPDATE public.notification_center_items
    SET operational_status='resolved',resolved_at=clock_timestamp(),resolution_type='completed'
    WHERE id=v_id AND profile_id=v_profile;

    SELECT operational_status INTO v_status FROM public.notification_center_items WHERE id=v_id;
    IF v_status <> 'resolved' THEN RAISE EXCEPTION 'Operational resolution was not persisted'; END IF;
  END IF;
END;
$block$;

ROLLBACK;
