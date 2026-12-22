-- Additive Web Push/PWA device foundation. External delivery remains disabled until explicitly activated.

BEGIN;

ALTER TABLE public.notification_preferences
  ADD COLUMN IF NOT EXISTS web_push_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS push_new_booking boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS push_cancellation boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS push_reschedule boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS push_attendance boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS push_waitlist boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS push_fit_registration boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS push_fit_cancellation boolean NOT NULL DEFAULT true;

CREATE TABLE IF NOT EXISTS public.owner_push_subscriptions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  endpoint text NOT NULL,
  p256dh text NOT NULL,
  auth text NOT NULL,
  device_name text,
  user_agent text,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked','expired')),
  last_seen_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id, endpoint)
);

CREATE TABLE IF NOT EXISTS public.push_delivery_attempts (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  subscription_id uuid REFERENCES public.owner_push_subscriptions(id) ON DELETE CASCADE,
  notification_job_id uuid REFERENCES public.notification_jobs(id) ON DELETE SET NULL,
  payload_hash text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','sent','failed','expired','skipped','cancelled')),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  status_code integer,
  last_error text,
  next_attempt_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE public.owner_push_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_delivery_attempts ENABLE ROW LEVEL SECURITY;

CREATE POLICY owner_push_subscriptions_owner ON public.owner_push_subscriptions
  FOR ALL TO authenticated
  USING (profile_id = auth.uid())
  WITH CHECK (profile_id = auth.uid());

CREATE POLICY push_delivery_attempts_owner ON public.push_delivery_attempts
  FOR SELECT TO authenticated
  USING (profile_id = auth.uid());

REVOKE ALL ON TABLE public.owner_push_subscriptions, public.push_delivery_attempts
  FROM PUBLIC, anon, authenticator, booking_api, service_role;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.owner_push_subscriptions TO authenticated;
GRANT SELECT ON TABLE public.push_delivery_attempts TO authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.owner_push_subscriptions TO booking_api;
GRANT SELECT, INSERT, UPDATE ON TABLE public.push_delivery_attempts TO booking_api;

CREATE TRIGGER phase2b_pilot_write_gate_push_subscriptions
  BEFORE INSERT OR UPDATE OR DELETE ON public.owner_push_subscriptions
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE TRIGGER phase2b_pilot_write_gate_push_attempts
  BEFORE INSERT OR UPDATE OR DELETE ON public.push_delivery_attempts
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE INDEX IF NOT EXISTS owner_push_subscriptions_profile_status_idx
  ON public.owner_push_subscriptions(profile_id, status, updated_at DESC);
CREATE INDEX IF NOT EXISTS push_delivery_attempts_job_status_idx
  ON public.push_delivery_attempts(notification_job_id, status, updated_at DESC);

CREATE OR REPLACE FUNCTION public.notification_appointment_push_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_key text;
  v_event text;
  v_title text;
  v_body text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_key := 'push:appointment:' || NEW.id || ':created';
    v_event := 'appointment_created_push';
    v_title := 'הזמנה חדשה';
    v_body := 'תור חדש נוצר במערכת.';
  ELSIF OLD.status IS DISTINCT FROM NEW.status AND NEW.status = 'cancelled' THEN
    v_key := 'push:appointment:' || NEW.id || ':cancelled';
    v_event := 'appointment_cancelled_push';
    v_title := 'תור בוטל';
    v_body := 'תור בוטל והזמינות מתעדכנת.';
  ELSIF OLD.start_time IS DISTINCT FROM NEW.start_time OR OLD.end_time IS DISTINCT FROM NEW.end_time THEN
    v_key := 'push:appointment:' || NEW.id || ':rescheduled:' || NEW.start_time::text;
    v_event := 'appointment_rescheduled_push';
    v_title := 'מועד התור שונה';
    v_body := 'מועד התור עודכן במערכת.';
  ELSE
    RETURN NEW;
  END IF;

  INSERT INTO public.notification_jobs(
    profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,
    deduplication_key,scheduled_at,status,provider
  )
  SELECT NEW.profile_id,v_event,NEW.id::text,'owner',NEW.profile_id::text,'push',
         jsonb_build_object('title',v_title,'body',v_body,'url','/panel','appointment_id',NEW.id),
         v_key,clock_timestamp(),'pending','disabled'
  FROM public.notification_preferences p
  WHERE p.profile_id=NEW.profile_id
    AND p.web_push_enabled=true
    AND (
      (TG_OP='INSERT' AND p.push_new_booking=true)
      OR (TG_OP='UPDATE' AND NEW.status='cancelled' AND p.push_cancellation=true)
      OR (TG_OP='UPDATE' AND NEW.status<> 'cancelled' AND p.push_reschedule=true)
    )
  ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_appointment_push_event_insert_update ON public.appointments;
CREATE TRIGGER notification_appointment_push_event_insert_update
AFTER INSERT OR UPDATE OF status,start_time,end_time ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.notification_appointment_push_event();

CREATE OR REPLACE FUNCTION public.notification_waitlist_push_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  INSERT INTO public.notification_jobs(
    profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,
    deduplication_key,scheduled_at,status,provider
  )
  SELECT NEW.profile_id,'waitlist_request_push',NEW.id::text,'owner',NEW.profile_id::text,'push',
         jsonb_build_object('title','בקשת רשימת המתנה','body','בקשה חדשה נרשמה למילוי תור.','url','/panel','request_id',NEW.id),
         'push:waitlist:'||NEW.id||':created',clock_timestamp(),'pending','disabled'
  FROM public.notification_preferences p
  WHERE p.profile_id=NEW.profile_id AND p.web_push_enabled=true AND p.push_waitlist=true
  ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_waitlist_push_event_insert ON public.booking_requests;
CREATE TRIGGER notification_waitlist_push_event_insert
AFTER INSERT ON public.booking_requests
FOR EACH ROW EXECUTE FUNCTION public.notification_waitlist_push_event();

CREATE OR REPLACE FUNCTION public.notification_fit_push_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_key text; v_event text; v_title text; v_body text;
BEGIN
  IF TG_OP='INSERT' THEN
    v_key:='push:registration:'||NEW.id||':created'; v_event:='group_fitness_registration_push';
    v_title:='הרשמה לשיעור'; v_body:='נרשמה משתתפת/ה לשיעור קבוצתי.';
  ELSIF OLD.status IS DISTINCT FROM NEW.status AND NEW.status='cancelled' THEN
    v_key:='push:registration:'||NEW.id||':cancelled'; v_event:='group_fitness_cancellation_push';
    v_title:='הרשמה בוטלה'; v_body:='התפנה מקום בשיעור הקבוצתי.';
  ELSE
    RETURN NEW;
  END IF;

  INSERT INTO public.notification_jobs(
    profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,
    deduplication_key,scheduled_at,status,provider
  )
  SELECT NEW.profile_id,v_event,NEW.id::text,'owner',NEW.profile_id::text,'push',
         jsonb_build_object('title',v_title,'body',v_body,'url','/panel','registration_id',NEW.id,'session_id',NEW.session_id),
         v_key,clock_timestamp(),'pending','disabled'
  FROM public.notification_preferences p
  WHERE p.profile_id=NEW.profile_id AND p.web_push_enabled=true
    AND ((TG_OP='INSERT' AND p.push_fit_registration=true)
         OR (TG_OP='UPDATE' AND p.push_fit_cancellation=true))
  ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_fit_push_event_insert_update ON public.trainer_registrations;
CREATE TRIGGER notification_fit_push_event_insert_update
AFTER INSERT OR UPDATE OF status ON public.trainer_registrations
FOR EACH ROW EXECUTE FUNCTION public.notification_fit_push_event();

COMMIT;
