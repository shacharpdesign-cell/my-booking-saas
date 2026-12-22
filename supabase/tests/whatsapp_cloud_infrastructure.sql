BEGIN;

UPDATE phase2_private.pilot_control SET writes_enabled=true WHERE singleton=true;

DO $block$
DECLARE
  v_profile_a uuid;
  v_profile_b uuid;
  v_connection_id uuid;
  v_event_key text := repeat('a',64);
BEGIN
  SELECT id INTO v_profile_a FROM public.profiles ORDER BY id LIMIT 1;
  SELECT id INTO v_profile_b FROM public.profiles WHERE id IS DISTINCT FROM v_profile_a ORDER BY id LIMIT 1;

  IF to_regclass('public.whatsapp_connections') IS NULL
     OR to_regclass('public.whatsapp_webhook_events') IS NULL
     OR to_regclass('public.whatsapp_usage') IS NULL
     OR to_regclass('public.whatsapp_smart_growth_actions') IS NULL THEN
    RAISE EXCEPTION 'WhatsApp Cloud infrastructure tables are missing';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='whatsapp_connections'
      AND column_name IN ('access_token','app_secret','client_secret','webhook_secret')
  ) THEN
    RAISE EXCEPTION 'A WhatsApp secret column is exposed in database metadata';
  END IF;

  IF v_profile_a IS NULL THEN
    RAISE NOTICE 'No synthetic profile available; WhatsApp schema-only assertions passed';
  ELSE
    INSERT INTO public.whatsapp_connections(profile_id,status,credential_reference,permission_status)
    VALUES(v_profile_a,'awaiting_setup','env:META_WHATSAPP_TOKEN_BUSINESS_A','{"mode":"simulated","verified":false}'::jsonb)
    RETURNING id INTO v_connection_id;

    BEGIN
      INSERT INTO public.whatsapp_connections(profile_id,status,credential_reference,permission_status)
      VALUES(v_profile_a,'disconnected','env:SECOND_REFERENCE','{}'::jsonb);
      RAISE EXCEPTION 'Duplicate tenant WhatsApp connection was accepted';
    EXCEPTION WHEN unique_violation THEN
      NULL;
    END;

    INSERT INTO public.whatsapp_webhook_events(deduplication_key,waba_id,phone_number_id,provider_message_id,event_type,status,payload_hash,tenant_profile_id,processing_status)
    VALUES(v_event_key,'waba-a','phone-a','wamid-a','messages_status','delivered',repeat('b',64),v_profile_a,'processed')
    ON CONFLICT(deduplication_key) DO NOTHING;

    BEGIN
      INSERT INTO public.whatsapp_webhook_events(deduplication_key,waba_id,phone_number_id,provider_message_id,event_type,status,payload_hash,tenant_profile_id,processing_status)
      VALUES(v_event_key,'waba-a','phone-a','wamid-a','messages_status','delivered',repeat('c',64),v_profile_a,'processed');
      RAISE EXCEPTION 'Duplicate webhook event was accepted';
    EXCEPTION WHEN unique_violation THEN
      NULL;
    END;

    INSERT INTO public.whatsapp_usage(profile_id,channel,category,template_name,delivery_state,recipient_kind,recipient_reference_hash)
    VALUES(v_profile_a,'whatsapp','utility','mybooking_appointment_confirmed','submitted','customer',repeat('d',64));

    IF v_profile_b IS NOT NULL THEN
      BEGIN
        UPDATE public.whatsapp_connections SET profile_id=v_profile_b WHERE id=v_connection_id;
        RAISE EXCEPTION 'Cross-tenant WhatsApp connection reassignment was accepted';
      EXCEPTION WHEN foreign_key_violation OR unique_violation OR check_violation THEN
        NULL;
      END;
    END IF;
  END IF;
END;
$block$;

UPDATE phase2_private.pilot_control SET writes_enabled=false WHERE singleton=true;
ROLLBACK;
