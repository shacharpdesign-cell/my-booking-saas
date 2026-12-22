-- Additive customer Web Push subscriptions. External delivery remains disabled until approved.

BEGIN;

CREATE TABLE IF NOT EXISTS public.customer_push_subscriptions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid REFERENCES public.appointments(id) ON DELETE CASCADE,
  waitlist_request_id uuid REFERENCES public.booking_requests(id) ON DELETE CASCADE,
  management_token_hash text NOT NULL CHECK (management_token_hash ~ '^[0-9a-f]{64}$'),
  endpoint text NOT NULL,
  p256dh text NOT NULL,
  auth text NOT NULL,
  device_name text,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked','expired')),
  confirmation_enabled boolean NOT NULL DEFAULT true,
  reminder_enabled boolean NOT NULL DEFAULT true,
  cancellation_enabled boolean NOT NULL DEFAULT true,
  reschedule_enabled boolean NOT NULL DEFAULT true,
  attendance_enabled boolean NOT NULL DEFAULT true,
  waitlist_enabled boolean NOT NULL DEFAULT true,
  last_seen_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT customer_push_target_exactly_one CHECK (
    (appointment_id IS NOT NULL AND waitlist_request_id IS NULL)
    OR (appointment_id IS NULL AND waitlist_request_id IS NOT NULL)
  ),
  UNIQUE(profile_id, management_token_hash, endpoint)
);

CREATE TABLE IF NOT EXISTS public.customer_push_delivery_attempts (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  subscription_id uuid REFERENCES public.customer_push_subscriptions(id) ON DELETE CASCADE,
  notification_job_id uuid REFERENCES public.notification_jobs(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','sent','failed','expired','skipped','cancelled')),
  attempt_count integer NOT NULL DEFAULT 0,
  status_code integer,
  payload_hash text NOT NULL,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE public.customer_push_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_push_delivery_attempts ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.customer_push_subscriptions, public.customer_push_delivery_attempts
  FROM PUBLIC, anon, authenticated, authenticator, service_role, booking_api;

CREATE INDEX IF NOT EXISTS customer_push_subscriptions_profile_target_status_idx
  ON public.customer_push_subscriptions(profile_id, appointment_id, waitlist_request_id, status);
CREATE INDEX IF NOT EXISTS customer_push_attempts_job_status_idx
  ON public.customer_push_delivery_attempts(notification_job_id,status,updated_at DESC);

CREATE OR REPLACE FUNCTION public.customer_push_subscription_upsert(
  p_token_hash text,
  p_endpoint text,
  p_p256dh text,
  p_auth text,
  p_device_name text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_appointment_id uuid;
  v_subscription_id uuid;
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$'
     OR p_endpoint IS NULL OR char_length(p_endpoint) NOT BETWEEN 8 AND 2048
     OR p_endpoint !~ '^https://'
     OR p_p256dh IS NULL OR char_length(p_p256dh) NOT BETWEEN 8 AND 512
     OR p_auth IS NULL OR char_length(p_auth) NOT BETWEEN 8 AND 512 THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Invalid customer push subscription';
  END IF;

  SELECT t.appointment_id,a.profile_id INTO v_appointment_id,v_profile_id
  FROM phase2_private.appointment_cancellation_tokens t
  JOIN public.appointments a ON a.id=t.appointment_id
  WHERE t.token_hash=p_token_hash AND t.expires_at>clock_timestamp()
    AND a.status='scheduled'
  LIMIT 1;
  IF v_appointment_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Authorized booking token required';
  END IF;

  INSERT INTO public.customer_push_subscriptions(
    profile_id,appointment_id,management_token_hash,endpoint,p256dh,auth,device_name,status,last_seen_at,updated_at
  ) VALUES(
    v_profile_id,v_appointment_id,p_token_hash,p_endpoint,p_p256dh,p_auth,
    NULLIF(btrim(coalesce(p_device_name,'')),'') ,'active',clock_timestamp(),clock_timestamp()
  )
  ON CONFLICT(profile_id,management_token_hash,endpoint) DO UPDATE SET
    p256dh=EXCLUDED.p256dh,auth=EXCLUDED.auth,
    device_name=COALESCE(EXCLUDED.device_name,public.customer_push_subscriptions.device_name),
    status='active',revoked_at=NULL,last_seen_at=clock_timestamp(),updated_at=clock_timestamp()
  RETURNING id INTO v_subscription_id;
  RETURN v_subscription_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.customer_push_subscription_revoke(
  p_token_hash text,
  p_endpoint text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN false; END IF;
  UPDATE public.customer_push_subscriptions
  SET status='revoked',revoked_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE management_token_hash=p_token_hash
    AND (p_endpoint IS NULL OR p_endpoint='' OR endpoint=p_endpoint);
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.customer_waitlist_push_subscription_upsert(
  p_waitlist_token_hash text,
  p_endpoint text,
  p_p256dh text,
  p_auth text,
  p_device_name text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_request_id uuid;
  v_subscription_id uuid;
BEGIN
  IF p_waitlist_token_hash IS NULL OR p_waitlist_token_hash !~ '^[0-9a-f]{64}$'
     OR p_endpoint IS NULL OR p_endpoint !~ '^https://' THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Invalid customer waitlist push subscription';
  END IF;
  SELECT r.profile_id,r.id INTO v_profile_id,v_request_id
  FROM public.booking_requests r
  WHERE r.management_token_hash=p_waitlist_token_hash
    AND r.offer_consent=true AND r.status IN ('open','offered')
  LIMIT 1;
  IF v_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Authorized waitlist token required';
  END IF;

  INSERT INTO public.customer_push_subscriptions(
    profile_id,waitlist_request_id,management_token_hash,endpoint,p256dh,auth,device_name,status,last_seen_at,updated_at
  ) VALUES(
    v_profile_id,v_request_id,p_waitlist_token_hash,p_endpoint,p_p256dh,p_auth,
    NULLIF(btrim(coalesce(p_device_name,'')),''),'active',clock_timestamp(),clock_timestamp()
  )
  ON CONFLICT(profile_id,management_token_hash,endpoint) DO UPDATE SET
    p256dh=EXCLUDED.p256dh,auth=EXCLUDED.auth,status='active',revoked_at=NULL,
    last_seen_at=clock_timestamp(),updated_at=clock_timestamp()
  RETURNING id INTO v_subscription_id;
  RETURN v_subscription_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.customer_push_subscription_upsert(text,text,text,text,text)
  FROM PUBLIC, authenticated, service_role;
REVOKE ALL ON FUNCTION public.customer_push_subscription_revoke(text,text)
  FROM PUBLIC, authenticated, service_role;
REVOKE ALL ON FUNCTION public.customer_waitlist_push_subscription_upsert(text,text,text,text,text)
  FROM PUBLIC, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_push_subscription_upsert(text,text,text,text,text) TO anon;
GRANT EXECUTE ON FUNCTION public.customer_push_subscription_revoke(text,text) TO anon;
GRANT EXECUTE ON FUNCTION public.customer_waitlist_push_subscription_upsert(text,text,text,text,text) TO anon;

CREATE OR REPLACE FUNCTION public.customer_appointment_push_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_key text; v_event text; v_title text; v_body text; v_scheduled timestamptz;
BEGIN
  IF TG_OP='INSERT' THEN
    v_key='customer_push:appointment:'||NEW.id||':confirmed'; v_event='booking_confirmed_customer_push';
    v_title='התור נקבע'; v_body='קיבלת אישור לתור. ניתן לראות את פרטי הניהול בקישור המאובטח.';
    v_scheduled=clock_timestamp();
  ELSIF OLD.status IS DISTINCT FROM NEW.status AND NEW.status='cancelled' THEN
    UPDATE public.notification_jobs SET status='cancelled',updated_at=clock_timestamp(),last_error='Invalidated after cancellation'
    WHERE profile_id=NEW.profile_id AND recipient_reference=NEW.id::text AND channel='customer_push' AND status IN ('pending','scheduled','processing','failed');
    v_key='customer_push:appointment:'||NEW.id||':cancelled'; v_event='appointment_cancelled_customer_push';
    v_title='התור בוטל'; v_body='התור בוטל. פרטי הניהול נשמרו בקישור המקורי.';
    v_scheduled=clock_timestamp();
  ELSIF OLD.start_time IS DISTINCT FROM NEW.start_time OR OLD.end_time IS DISTINCT FROM NEW.end_time THEN
    UPDATE public.notification_jobs SET status='cancelled',updated_at=clock_timestamp(),last_error='Invalidated after reschedule'
    WHERE profile_id=NEW.profile_id AND recipient_reference=NEW.id::text AND channel='customer_push' AND status IN ('pending','scheduled','processing','failed');
    v_key='customer_push:appointment:'||NEW.id||':rescheduled:'||NEW.start_time::text; v_event='appointment_rescheduled_customer_push';
    v_title='מועד התור שונה'; v_body='מועד התור עודכן. פתח את קישור הניהול כדי לראות פרטים.';
    v_scheduled=clock_timestamp();
  ELSE
    RETURN NEW;
  END IF;

  INSERT INTO public.notification_jobs(
    profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,scheduled_at,status,provider
  )
  SELECT NEW.profile_id,v_event,NEW.id::text,'customer',NEW.id::text,'customer_push',
         jsonb_build_object('title',v_title,'body',v_body,'url','/manage','appointment_id',NEW.id),
         v_key,clock_timestamp(),'pending','disabled'
  FROM public.customer_push_subscriptions s
  WHERE s.profile_id=NEW.profile_id AND s.appointment_id=NEW.id AND s.status='active'
    AND ((TG_OP='INSERT' AND s.confirmation_enabled=true)
         OR (TG_OP='UPDATE' AND NEW.status='cancelled' AND s.cancellation_enabled=true)
         OR (TG_OP='UPDATE' AND NEW.status<> 'cancelled' AND s.reschedule_enabled=true))
  ON CONFLICT(profile_id,deduplication_key) DO NOTHING;

  IF TG_OP='INSERT' THEN
    INSERT INTO public.notification_jobs(
      profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,scheduled_at,status,provider
    )
    SELECT NEW.profile_id,'appointment_reminder_customer_push',NEW.id::text,'customer',NEW.id::text,'customer_push',
           jsonb_build_object('title','תזכורת לתור','body','יש תור קרוב. פתח את קישור הניהול לעדכון או ביטול.','url','/manage','appointment_id',NEW.id),
           'customer_push:appointment:'||NEW.id||':reminder:24',GREATEST(clock_timestamp(),NEW.start_time-interval '24 hours'),'scheduled','disabled'
    FROM public.customer_push_subscriptions s
    WHERE s.profile_id=NEW.profile_id AND s.appointment_id=NEW.id AND s.status='active' AND s.reminder_enabled=true
      AND NEW.start_time>clock_timestamp()+interval '24 hours'
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS customer_appointment_push_event_insert_update ON public.appointments;
CREATE TRIGGER customer_appointment_push_event_insert_update
AFTER INSERT OR UPDATE OF status,start_time,end_time ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.customer_appointment_push_event();

CREATE OR REPLACE FUNCTION public.customer_attendance_push_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  INSERT INTO public.notification_jobs(
    profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,scheduled_at,status,provider
  )
  SELECT c.profile_id,'appointment_attendance_customer_push',NEW.appointment_id::text,'customer',NEW.appointment_id::text,'customer_push',
         jsonb_build_object('title','אישור נוכחות','body','אשר את הגעתך לתור בקישור הניהול המאובטח.','url','/manage','appointment_id',NEW.appointment_id),
         'customer_push:appointment:'||NEW.appointment_id||':attendance:'||NEW.id,GREATEST(clock_timestamp(),NEW.requested_at), 'pending','disabled'
  FROM public.attendance_confirmations c
  JOIN public.customer_push_subscriptions s ON s.profile_id=c.profile_id AND s.appointment_id=c.appointment_id AND s.status='active'
  WHERE c.id=NEW.id AND s.attendance_enabled=true
  ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS customer_attendance_push_event_insert ON public.attendance_confirmations;
CREATE TRIGGER customer_attendance_push_event_insert
AFTER INSERT ON public.attendance_confirmations
FOR EACH ROW EXECUTE FUNCTION public.customer_attendance_push_event();

CREATE OR REPLACE FUNCTION public.customer_waitlist_offer_push_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  INSERT INTO public.notification_jobs(
    profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,scheduled_at,status,provider
  )
  SELECT r.profile_id,'waitlist_offer_customer_push',NEW.id::text,'customer',NEW.waitlist_request_id::text,'customer_push',
         jsonb_build_object('title','הצעת תור זמינה','body','נפתחה הצעה שמיועדת לרשימת המתנה. פתח את קישור הניהול לאישור.','url','/manage','offer_id',NEW.id),
         'customer_push:waitlist_offer:'||NEW.id,clock_timestamp(),'pending','disabled'
  FROM public.booking_requests r
  JOIN public.customer_push_subscriptions s ON s.profile_id=r.profile_id AND s.waitlist_request_id=r.id AND s.status='active'
  WHERE r.id=NEW.waitlist_request_id AND NEW.status='offered' AND r.offer_consent=true AND s.waitlist_enabled=true
  ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS customer_waitlist_offer_push_event_insert ON public.availability_offers;
CREATE TRIGGER customer_waitlist_offer_push_event_insert
AFTER INSERT ON public.availability_offers
FOR EACH ROW EXECUTE FUNCTION public.customer_waitlist_offer_push_event();

COMMIT;
