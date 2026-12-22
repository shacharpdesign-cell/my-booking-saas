-- Provider-independent Notifications & Automation foundation.
-- Additive only. No external provider or scheduler is activated.

ALTER TABLE public.notification_preferences
  ADD COLUMN IF NOT EXISTS attendance_confirmation_enabled boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS attendance_reminder_hours integer NOT NULL DEFAULT 24,
  ADD COLUMN IF NOT EXISTS additional_reminder_hours integer,
  ADD COLUMN IF NOT EXISTS quiet_hours_start time,
  ADD COLUMN IF NOT EXISTS quiet_hours_end time,
  ADD COLUMN IF NOT EXISTS manual_whatsapp_enabled boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS template_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS communication_preferences jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.notification_deliveries
  ADD COLUMN IF NOT EXISTS scheduled_at timestamptz,
  ADD COLUMN IF NOT EXISTS category text,
  ADD COLUMN IF NOT EXISTS deduplication_key text,
  ADD COLUMN IF NOT EXISTS payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS recipient_kind text,
  ADD COLUMN IF NOT EXISTS recipient_reference text,
  ADD COLUMN IF NOT EXISTS provider text NOT NULL DEFAULT 'disabled';

CREATE TABLE IF NOT EXISTS public.notification_center_items (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  event_type text NOT NULL,
  event_identity text NOT NULL,
  recipient_kind text NOT NULL CHECK (recipient_kind IN ('owner','customer')),
  recipient_reference text,
  channel text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  deduplication_key text NOT NULL,
  link_type text,
  link_reference text,
  is_read boolean NOT NULL DEFAULT false,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  scheduled_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id, deduplication_key)
);

CREATE TABLE IF NOT EXISTS public.notification_jobs (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  event_type text NOT NULL,
  event_identity text NOT NULL,
  recipient_kind text NOT NULL CHECK (recipient_kind IN ('owner','customer')),
  recipient_reference text,
  channel text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  deduplication_key text NOT NULL,
  scheduled_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','scheduled','processing','simulated','sent','delivered','failed','cancelled','skipped')),
  provider text NOT NULL DEFAULT 'disabled',
  provider_message_id text,
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  next_attempt_at timestamptz,
  claimed_at timestamptz,
  claimed_by text,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id, deduplication_key)
);

CREATE TABLE IF NOT EXISTS public.attendance_confirmations (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  customer_id uuid,
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  status text NOT NULL DEFAULT 'awaiting_confirmation' CHECK (status IN ('awaiting_confirmation','confirmed','cancelled','expired','invalidated')),
  requested_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  confirmed_at timestamptz,
  expires_at timestamptz NOT NULL,
  invalidated_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.notification_usage (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  channel text NOT NULL,
  category text NOT NULL,
  delivery_state text NOT NULL CHECK (delivery_state IN ('simulated','sent','delivered','failed','skipped','cancelled')),
  message_count integer NOT NULL DEFAULT 1 CHECK (message_count >= 0),
  estimated_cost_minor integer NOT NULL DEFAULT 0 CHECK (estimated_cost_minor >= 0),
  currency text NOT NULL DEFAULT 'ILS',
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.notification_provider_config (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'disabled' CHECK (provider IN ('disabled','simulated','whatsapp_cloud')),
  business_sender_identity text,
  whatsapp_business_account_reference text,
  phone_number_id text,
  template_language text,
  template_identifiers jsonb NOT NULL DEFAULT '{}'::jsonb,
  webhook_secret_hash text,
  activated_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE public.notification_center_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_confirmations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_provider_config ENABLE ROW LEVEL SECURITY;

CREATE POLICY notification_center_owner ON public.notification_center_items
  FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY notification_jobs_owner ON public.notification_jobs
  FOR SELECT TO authenticated USING (profile_id = auth.uid());
CREATE POLICY attendance_confirmations_owner ON public.attendance_confirmations
  FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY notification_usage_owner ON public.notification_usage
  FOR SELECT TO authenticated USING (profile_id = auth.uid());
CREATE POLICY notification_provider_owner ON public.notification_provider_config
  FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());

REVOKE ALL ON TABLE public.notification_center_items, public.notification_jobs,
  public.attendance_confirmations, public.notification_usage,
  public.notification_provider_config
  FROM PUBLIC, anon, authenticator, booking_api, service_role;

GRANT SELECT, INSERT, UPDATE ON TABLE public.notification_center_items TO authenticated;
GRANT SELECT ON TABLE public.notification_jobs TO authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.attendance_confirmations TO authenticated;
GRANT SELECT ON TABLE public.notification_usage TO authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.notification_provider_config TO authenticated;
GRANT SELECT, UPDATE ON TABLE public.notification_jobs TO booking_api;
GRANT SELECT, INSERT ON TABLE public.notification_usage TO booking_api;

CREATE TRIGGER phase2b_pilot_write_gate_notification_center
  BEFORE INSERT OR UPDATE OR DELETE ON public.notification_center_items
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_notification_jobs
  BEFORE INSERT OR UPDATE OR DELETE ON public.notification_jobs
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_attendance
  BEFORE INSERT OR UPDATE OR DELETE ON public.attendance_confirmations
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_notification_usage
  BEFORE INSERT OR UPDATE OR DELETE ON public.notification_usage
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_notification_provider
  BEFORE INSERT OR UPDATE OR DELETE ON public.notification_provider_config
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE INDEX IF NOT EXISTS notification_center_owner_read_created_idx
  ON public.notification_center_items(profile_id, is_read, created_at DESC);
CREATE INDEX IF NOT EXISTS notification_center_event_type_idx
  ON public.notification_center_items(profile_id, event_type, created_at DESC);
CREATE INDEX IF NOT EXISTS notification_jobs_due_idx
  ON public.notification_jobs(status, scheduled_at, next_attempt_at);
CREATE INDEX IF NOT EXISTS notification_jobs_profile_status_idx
  ON public.notification_jobs(profile_id, status, scheduled_at);
CREATE INDEX IF NOT EXISTS attendance_appointment_status_idx
  ON public.attendance_confirmations(appointment_id, status, expires_at);

CREATE OR REPLACE FUNCTION public.notification_owner_list(
  p_event_type text DEFAULT NULL,
  p_limit integer DEFAULT 50
)
RETURNS TABLE(
  id uuid, event_type text, event_identity text, payload jsonb, link_type text,
  link_reference text, is_read boolean, created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  RETURN QUERY
  SELECT n.id,n.event_type,n.event_identity,n.payload,n.link_type,n.link_reference,n.is_read,n.created_at
  FROM public.notification_center_items n
  WHERE n.profile_id=v_profile_id
    AND n.recipient_kind='owner'
    AND (p_event_type IS NULL OR p_event_type='' OR n.event_type=p_event_type)
  ORDER BY n.created_at DESC
  LIMIT GREATEST(1,LEAST(COALESCE(p_limit,50),200));
END;
$function$;

CREATE OR REPLACE FUNCTION public.notification_owner_mark_read(p_notification_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.notification_center_items
  SET is_read=true,read_at=clock_timestamp()
  WHERE id=p_notification_id AND profile_id=v_profile_id AND recipient_kind='owner';
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.notification_owner_mark_all_read()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_count integer;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.notification_center_items
  SET is_read=true,read_at=clock_timestamp()
  WHERE profile_id=v_profile_id AND recipient_kind='owner' AND is_read=false;
  GET DIAGNOSTICS v_count=ROW_COUNT;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION public.notification_owner_list(text,integer),
  public.notification_owner_mark_read(uuid),
  public.notification_owner_mark_all_read()
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.notification_owner_list(text,integer)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.notification_owner_mark_read(uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.notification_owner_mark_all_read()
  TO authenticated;

CREATE OR REPLACE FUNCTION public.customer_confirm_attendance(p_token_hash text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_confirmation public.attendance_confirmations%ROWTYPE;
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN
    RETURN 'INVALID_TOKEN';
  END IF;

  SELECT c.* INTO v_confirmation
  FROM public.attendance_confirmations c
  JOIN public.appointments a ON a.id=c.appointment_id
  WHERE c.token_hash=lower(p_token_hash)
    AND a.status='scheduled'
  FOR UPDATE;

  IF NOT FOUND THEN RETURN 'INVALID_TOKEN'; END IF;
  IF v_confirmation.status='cancelled' OR v_confirmation.status='invalidated' THEN RETURN 'INVALIDATED'; END IF;
  IF v_confirmation.expires_at <= clock_timestamp() THEN
    UPDATE public.attendance_confirmations
    SET status='expired',updated_at=clock_timestamp()
    WHERE id=v_confirmation.id;
    RETURN 'EXPIRED';
  END IF;
  IF v_confirmation.status='confirmed' THEN RETURN 'CONFIRMED'; END IF;

  UPDATE public.attendance_confirmations
  SET status='confirmed',confirmed_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE id=v_confirmation.id;
  RETURN 'CONFIRMED';
END;
$function$;

CREATE OR REPLACE FUNCTION public.customer_attendance_status(p_token_hash text)
RETURNS TABLE(status text, appointment_status text, expires_at timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN; END IF;
  RETURN QUERY
  SELECT c.status,a.status,c.expires_at
  FROM public.attendance_confirmations c
  JOIN public.appointments a ON a.id=c.appointment_id
  WHERE c.token_hash=lower(p_token_hash)
    AND c.expires_at>clock_timestamp()
    AND c.status NOT IN ('cancelled','invalidated');
END;
$function$;

CREATE OR REPLACE FUNCTION public.notification_scheduler_claim(p_worker text,p_limit integer DEFAULT 10)
RETURNS TABLE(job_id uuid,event_type text,deduplication_key text,payload jsonb,attempt_count integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_limit integer := GREATEST(1,LEAST(COALESCE(p_limit,10),100));
  v_job public.notification_jobs%ROWTYPE;
BEGIN
  IF p_worker IS NULL OR char_length(btrim(p_worker))<3 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Worker identity required';
  END IF;

  UPDATE public.notification_jobs
  SET status='pending',claimed_at=NULL,claimed_by=NULL,
      updated_at=clock_timestamp(),last_error='STALE_CLAIM_RECOVERED'
  WHERE status='processing'
    AND claimed_at IS NOT NULL
    AND claimed_at < clock_timestamp()-interval '30 minutes';

  FOR v_job IN
    SELECT j.*
    FROM public.notification_jobs j
    WHERE j.status IN ('pending','scheduled','failed')
      AND j.scheduled_at <= clock_timestamp()
      AND (j.next_attempt_at IS NULL OR j.next_attempt_at <= clock_timestamp())
    ORDER BY j.scheduled_at,j.created_at
    LIMIT v_limit
  LOOP
    UPDATE public.notification_jobs j
    SET status='processing',claimed_at=clock_timestamp(),claimed_by=btrim(p_worker),updated_at=clock_timestamp()
    WHERE j.id=v_job.id
      AND j.status IN ('pending','scheduled','failed');

    IF FOUND THEN
      RETURN QUERY SELECT v_job.id,v_job.event_type,v_job.deduplication_key,v_job.payload,v_job.attempt_count;
    END IF;
  END LOOP;
  RETURN;
END;
$function$;

REVOKE ALL ON FUNCTION public.customer_confirm_attendance(text),
  public.customer_attendance_status(text),public.notification_scheduler_claim(text,integer)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_confirm_attendance(text),
  public.customer_attendance_status(text) TO booking_api;
GRANT EXECUTE ON FUNCTION public.notification_scheduler_claim(text,integer)
  TO booking_api;

CREATE OR REPLACE FUNCTION public.notification_appointment_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_kind text;
DECLARE v_dedup text;
BEGIN
  IF TG_OP='INSERT' THEN
    v_kind='booking_created';
    v_dedup='appointment:'||NEW.id||':booking_created';
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
    VALUES(NEW.profile_id,v_kind,NEW.id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','הזמנה חדשה','body','נוצר תור חדש במערכת.','appointment_id',NEW.id),v_dedup,'appointment',NEW.id::text)
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
    INSERT INTO public.notification_jobs(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,scheduled_at,status,provider)
    VALUES(NEW.profile_id,'booking_confirmed',NEW.id::text,'customer',COALESCE(NEW.customer_id::text,''),'internal',jsonb_build_object('appointment_id',NEW.id),'appointment:'||NEW.id||':booking_confirmed',clock_timestamp(),'pending','simulated')
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
    RETURN NEW;
  END IF;

  IF TG_OP='UPDATE' THEN
    IF OLD.status IS DISTINCT FROM NEW.status AND NEW.status='cancelled' THEN
      v_dedup='appointment:'||NEW.id||':cancelled';
      INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
      VALUES(NEW.profile_id,'appointment_cancelled',NEW.id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','תור בוטל','body','תור בוטל והזמינות מתעדכנת.','appointment_id',NEW.id),v_dedup,'appointment',NEW.id::text)
      ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
      UPDATE public.notification_jobs SET status='cancelled',updated_at=clock_timestamp()
      WHERE profile_id=NEW.profile_id AND event_identity=NEW.id::text AND status IN ('pending','scheduled','processing','failed');
      UPDATE public.attendance_confirmations SET status='cancelled',invalidated_at=clock_timestamp(),updated_at=clock_timestamp()
      WHERE appointment_id=NEW.id;
    ELSIF OLD.start_time IS DISTINCT FROM NEW.start_time OR OLD.end_time IS DISTINCT FROM NEW.end_time THEN
      v_dedup='appointment:'||NEW.id||':rescheduled:'||NEW.start_time::text;
      UPDATE public.notification_jobs SET status='cancelled',updated_at=clock_timestamp(),last_error='Invalidated after reschedule'
      WHERE profile_id=NEW.profile_id AND event_identity=NEW.id::text AND status IN ('pending','scheduled','processing','failed');
      UPDATE public.attendance_confirmations SET status='invalidated',invalidated_at=clock_timestamp(),updated_at=clock_timestamp()
      WHERE appointment_id=NEW.id AND status='awaiting_confirmation';
      INSERT INTO public.attendance_confirmations(profile_id,appointment_id,customer_id,token_hash,status,expires_at)
      SELECT NEW.profile_id,NEW.id,NEW.customer_id,t.token_hash,'awaiting_confirmation',clock_timestamp()+interval '30 days'
      FROM phase2_private.appointment_cancellation_tokens t
      WHERE t.appointment_id=NEW.id
      ON CONFLICT(token_hash) DO UPDATE SET status='awaiting_confirmation',expires_at=EXCLUDED.expires_at,invalidated_at=NULL,updated_at=clock_timestamp();
      INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
      VALUES(NEW.profile_id,'appointment_rescheduled',NEW.id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','מועד התור שונה','body','מועד התור עודכן במערכת.','appointment_id',NEW.id),v_dedup,'appointment',NEW.id::text)
      ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_appointment_event_insert_update ON public.appointments;
CREATE TRIGGER notification_appointment_event_insert_update
AFTER INSERT OR UPDATE OF status,start_time,end_time ON public.appointments
FOR EACH ROW EXECUTE FUNCTION public.notification_appointment_event();

CREATE OR REPLACE FUNCTION public.notification_fit_registration_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_dedup text;
BEGIN
  IF TG_OP='INSERT' THEN
    v_dedup='registration:'||NEW.id||':created';
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
    VALUES(NEW.profile_id,'group_fitness_registration_created',NEW.id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','הרשמה לשיעור','body','נרשמה משתתפת/ה לשיעור קבוצתי.','registration_id',NEW.id),v_dedup,'class',NEW.session_id::text)
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  ELSIF TG_OP='UPDATE' AND OLD.status IS DISTINCT FROM NEW.status AND NEW.status='cancelled' THEN
    v_dedup='registration:'||NEW.id||':cancelled';
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
    VALUES(NEW.profile_id,'group_fitness_registration_cancelled',NEW.id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','הרשמה בוטלה','body','התפנה מקום בשיעור הקבוצתי.','registration_id',NEW.id,'session_id',NEW.session_id),v_dedup,'class',NEW.session_id::text)
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
    VALUES(NEW.profile_id,'group_fitness_capacity_available',NEW.session_id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','מקום פנוי בשיעור','body','מקומות פנויים זמינים לבדיקה ב-Smart Growth.','session_id',NEW.session_id),v_dedup||':capacity','class',NEW.session_id::text)
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.notification_attendance_token_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_appointment public.appointments%ROWTYPE;
BEGIN
  SELECT * INTO v_appointment FROM public.appointments WHERE id=NEW.appointment_id;
  IF FOUND AND v_appointment.status='scheduled' THEN
    INSERT INTO public.attendance_confirmations(profile_id,appointment_id,customer_id,token_hash,status,expires_at)
    VALUES(v_appointment.profile_id,v_appointment.id,v_appointment.customer_id,NEW.token_hash,'awaiting_confirmation',clock_timestamp()+interval '30 days')
    ON CONFLICT(token_hash) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_attendance_token_event_insert ON phase2_private.appointment_cancellation_tokens;
CREATE TRIGGER notification_attendance_token_event_insert
AFTER INSERT ON phase2_private.appointment_cancellation_tokens
FOR EACH ROW EXECUTE FUNCTION public.notification_attendance_token_event();

DROP TRIGGER IF EXISTS notification_fit_registration_event ON public.trainer_registrations;
CREATE TRIGGER notification_fit_registration_event
AFTER INSERT OR UPDATE OF status ON public.trainer_registrations
FOR EACH ROW EXECUTE FUNCTION public.notification_fit_registration_event();

CREATE OR REPLACE FUNCTION public.notification_smart_growth_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_dedup text;
BEGIN
  IF TG_OP='INSERT' THEN
    v_dedup='growth:'||NEW.id||':opportunity_created';
    INSERT INTO public.notification_center_items(profile_id,event_type,event_identity,recipient_kind,recipient_reference,channel,payload,deduplication_key,link_type,link_reference)
    VALUES(NEW.profile_id,'smart_growth_opportunity_created',NEW.id::text,'owner',NEW.profile_id::text,'internal',jsonb_build_object('title','הזדמנות Smart Growth','body',NEW.explanation,'opportunity_id',NEW.id),v_dedup,'growth',NEW.id::text)
    ON CONFLICT(profile_id,deduplication_key) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_smart_growth_event_insert ON public.smart_fill_opportunities;
CREATE TRIGGER notification_smart_growth_event_insert
AFTER INSERT ON public.smart_fill_opportunities
FOR EACH ROW EXECUTE FUNCTION public.notification_smart_growth_event();
