-- Additive foundations for cancellation decisions, automation, calendar, review,
-- branding, closure, and digital declarations. No hosted write or external delivery.

BEGIN;

CREATE TABLE IF NOT EXISTS public.cancellation_slot_decisions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid NOT NULL REFERENCES public.smart_fill_opportunities(id) ON DELETE CASCADE,
  appointment_id uuid REFERENCES public.appointments(id) ON DELETE SET NULL,
  decision text NOT NULL CHECK (decision IN ('automatic_refill','manual_refill','regular_booking','personal_lock','reopened')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','resolved','reopened')),
  selected_customer_id uuid REFERENCES public.customers(id) ON DELETE SET NULL,
  decided_by uuid,
  decided_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  reopened_at timestamptz,
  UNIQUE(profile_id, opportunity_id)
);

CREATE TABLE IF NOT EXISTS public.personal_slot_locks (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid REFERENCES public.smart_fill_opportunities(id) ON DELETE SET NULL,
  start_at timestamptz NOT NULL,
  end_at timestamptz NOT NULL,
  reason text,
  active boolean NOT NULL DEFAULT true,
  reopened_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT personal_slot_locks_window_check CHECK (end_at > start_at)
);

CREATE TABLE IF NOT EXISTS public.smart_fill_automation_rules (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  enabled boolean NOT NULL DEFAULT false,
  default_treatment text NOT NULL DEFAULT 'regular_booking'
    CHECK (default_treatment IN ('automatic_refill','manual_refill','regular_booking','personal_lock')),
  response_timeout_minutes integer NOT NULL DEFAULT 30 CHECK (response_timeout_minutes BETWEEN 1 AND 1440),
  fallback_treatment text NOT NULL DEFAULT 'regular_booking'
    CHECK (fallback_treatment IN ('automatic_refill','manual_refill','regular_booking','personal_lock')),
  max_customers integer NOT NULL DEFAULT 3 CHECK (max_customers BETWEEN 1 AND 10),
  offer_expiration_minutes integer NOT NULL DEFAULT 60 CHECK (offer_expiration_minutes BETWEEN 5 AND 1440),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.owner_calendar_connections (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'google',
  status text NOT NULL DEFAULT 'not_connected' CHECK (status IN ('not_connected','authorized','disabled','error')),
  oauth_state_hash text,
  calendar_id text,
  sync_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.calendar_event_contracts (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  action text NOT NULL CHECK (action IN ('create','update','cancel','add_to_google','download_ics')),
  contract_status text NOT NULL DEFAULT 'prepared' CHECK (contract_status IN ('prepared','simulated','completed','failed','cancelled')),
  ics_payload text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(profile_id, appointment_id, action)
);

ALTER TABLE public.owner_calendar_connections
  ADD COLUMN IF NOT EXISTS access_token_ciphertext text,
  ADD COLUMN IF NOT EXISTS refresh_token_ciphertext text,
  ADD COLUMN IF NOT EXISTS token_key_id text,
  ADD COLUMN IF NOT EXISTS access_token_expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS last_successful_sync_at timestamptz,
  ADD COLUMN IF NOT EXISTS sync_error text,
  ADD COLUMN IF NOT EXISTS sync_cursor text,
  ADD COLUMN IF NOT EXISTS mock_mode boolean NOT NULL DEFAULT true;

ALTER TABLE public.calendar_event_contracts
  ADD COLUMN IF NOT EXISTS google_event_id text,
  ADD COLUMN IF NOT EXISTS google_calendar_id text,
  ADD COLUMN IF NOT EXISTS external_event_hash text,
  ADD COLUMN IF NOT EXISTS ownership text NOT NULL DEFAULT 'internal'
    CHECK (ownership IN ('internal','external','unknown')),
  ADD COLUMN IF NOT EXISTS last_synced_at timestamptz;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS google_review_url text,
  ADD COLUMN IF NOT EXISTS review_request_delay_minutes integer NOT NULL DEFAULT 60,
  ADD COLUMN IF NOT EXISTS accent_color text,
  ADD COLUMN IF NOT EXISTS business_description text,
  ADD COLUMN IF NOT EXISTS logo_url text,
  ADD COLUMN IF NOT EXISTS cover_url text,
  ADD COLUMN IF NOT EXISTS shabbat_closure_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS jewish_holiday_closure_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS closure_before_entry_minutes integer NOT NULL DEFAULT 30,
  ADD COLUMN IF NOT EXISTS reopening_after_exit_minutes integer NOT NULL DEFAULT 30,
  ADD COLUMN IF NOT EXISTS health_declaration_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS health_declaration_template text,
  ADD COLUMN IF NOT EXISTS health_declaration_template_version integer NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS public.review_requests (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled','simulated','cancelled','expired')),
  scheduled_at timestamptz NOT NULL,
  delivered_at timestamptz,
  idempotency_key text NOT NULL,
  UNIQUE(profile_id, appointment_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS public.business_closure_exceptions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  local_date date NOT NULL,
  exception_type text NOT NULL CHECK (exception_type IN ('open_override','closed_override')),
  reason text,
  UNIQUE(profile_id, local_date)
);

CREATE TABLE IF NOT EXISTS public.health_declaration_acceptances (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE CASCADE,
  template_version integer NOT NULL,
  acknowledgment_text text,
  electronic_signature text,
  accepted_at timestamptz,
  deleted_at timestamptz,
  retention_until timestamptz,
  UNIQUE(profile_id, appointment_id, customer_id, template_version)
);

ALTER TABLE public.cancellation_slot_decisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.personal_slot_locks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.smart_fill_automation_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.owner_calendar_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calendar_event_contracts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.review_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_closure_exceptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.health_declaration_acceptances ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS cancellation_slot_owner ON public.cancellation_slot_decisions;
CREATE POLICY cancellation_slot_owner ON public.cancellation_slot_decisions FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS personal_lock_owner ON public.personal_slot_locks;
CREATE POLICY personal_lock_owner ON public.personal_slot_locks FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS smart_fill_rules_owner ON public.smart_fill_automation_rules;
CREATE POLICY smart_fill_rules_owner ON public.smart_fill_automation_rules FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS calendar_connection_owner ON public.owner_calendar_connections;
CREATE POLICY calendar_connection_owner ON public.owner_calendar_connections FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS calendar_contract_owner ON public.calendar_event_contracts;
CREATE POLICY calendar_contract_owner ON public.calendar_event_contracts FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS review_owner ON public.review_requests;
CREATE POLICY review_owner ON public.review_requests FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS closure_owner ON public.business_closure_exceptions;
CREATE POLICY closure_owner ON public.business_closure_exceptions FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
DROP POLICY IF EXISTS health_owner ON public.health_declaration_acceptances;
CREATE POLICY health_owner ON public.health_declaration_acceptances FOR ALL TO authenticated
  USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());

REVOKE ALL ON public.cancellation_slot_decisions, public.personal_slot_locks,
  public.smart_fill_automation_rules, public.owner_calendar_connections,
  public.calendar_event_contracts, public.review_requests,
  public.business_closure_exceptions, public.health_declaration_acceptances
  FROM PUBLIC, anon, authenticated, authenticator, service_role, booking_api;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.cancellation_slot_decisions,
  public.personal_slot_locks, public.smart_fill_automation_rules,
  public.owner_calendar_connections, public.calendar_event_contracts,
  public.review_requests, public.business_closure_exceptions,
  public.health_declaration_acceptances TO authenticated;

CREATE INDEX IF NOT EXISTS personal_slot_locks_active_window_idx
  ON public.personal_slot_locks(profile_id,active,start_at,end_at);
CREATE INDEX IF NOT EXISTS review_requests_due_idx
  ON public.review_requests(status,scheduled_at);
CREATE INDEX IF NOT EXISTS health_acceptances_owner_idx
  ON public.health_declaration_acceptances(profile_id,appointment_id,customer_id);

CREATE OR REPLACE FUNCTION phase2_private.guard_personal_slot_lock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  IF NEW.status IS DISTINCT FROM 'cancelled' AND EXISTS (
    SELECT 1 FROM public.personal_slot_locks l
    WHERE l.profile_id=NEW.profile_id AND l.active=true
      AND tstzrange(l.start_at,l.end_at,'[)') && tstzrange(NEW.start_time,NEW.end_time,'[)')
  ) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Slot is locked for personal use';
  END IF;
  RETURN NEW;
END;
$function$;

ALTER FUNCTION phase2_private.guard_personal_slot_lock() OWNER TO postgres;
REVOKE ALL ON FUNCTION phase2_private.guard_personal_slot_lock() FROM PUBLIC,anon,authenticated,booking_api,service_role;
GRANT EXECUTE ON FUNCTION phase2_private.guard_personal_slot_lock() TO booking_executor;

DROP TRIGGER IF EXISTS appointments_personal_slot_lock_guard ON public.appointments;
CREATE TRIGGER appointments_personal_slot_lock_guard
  BEFORE INSERT OR UPDATE OF start_time,end_time,status,profile_id ON public.appointments
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_personal_slot_lock();

CREATE OR REPLACE FUNCTION public.owner_unlock_personal_lock(p_lock_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_profile_id uuid:=phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.personal_slot_locks SET active=false,reopened_at=clock_timestamp()
  WHERE id=p_lock_id AND profile_id=v_profile_id AND active=true;
  RETURN FOUND;
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_unlock_personal_lock(uuid) FROM PUBLIC,anon,authenticated,booking_api,service_role;
GRANT EXECUTE ON FUNCTION public.owner_unlock_personal_lock(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.public_available_slots_safe(p_slug text,p_service_id uuid,p_local_date date)
RETURNS TABLE(start_at timestamptz,local_label text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_profile_id uuid; v_slot record;
BEGIN
  SELECT id INTO v_profile_id FROM public.profiles WHERE slug=p_slug AND business_status='active';
  IF NOT FOUND THEN RETURN; END IF;
  FOR v_slot IN SELECT s.start_at,s.local_label FROM public.public_available_slots(p_slug,p_service_id,p_local_date) s LOOP
    IF NOT EXISTS (
      SELECT 1 FROM public.personal_slot_locks l
      WHERE l.profile_id=v_profile_id AND l.active=true
        AND tstzrange(l.start_at,l.end_at,'[)') && tstzrange(v_slot.start_at,v_slot.start_at+make_interval(mins => coalesce((SELECT duration_minutes FROM public.services WHERE id=p_service_id AND profile_id=v_profile_id),0)),'[)')
    ) THEN
      RETURN QUERY SELECT v_slot.start_at,v_slot.local_label;
    END IF;
  END LOOP;
END;
$function$;
REVOKE ALL ON FUNCTION public.public_available_slots_safe(text,uuid,date) FROM PUBLIC,anon,authenticated,booking_api,service_role;
GRANT EXECUTE ON FUNCTION public.public_available_slots_safe(text,uuid,date) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.owner_decide_cancelled_slot(p_opportunity_id uuid,p_decision text,p_customer_id uuid DEFAULT NULL)
RETURNS TABLE(decision_id uuid, result_code text, lock_id uuid)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_opportunity public.smart_fill_opportunities%ROWTYPE;
  v_decision_id uuid;
  v_lock_id uuid;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_decision NOT IN ('automatic_refill','manual_refill','regular_booking','personal_lock') THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid cancellation decision';
  END IF;
  SELECT * INTO v_opportunity FROM public.smart_fill_opportunities
  WHERE id=p_opportunity_id AND profile_id=v_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Opportunity not found'; END IF;

  INSERT INTO public.cancellation_slot_decisions(profile_id,opportunity_id,decision,status,selected_customer_id,decided_by)
  VALUES(v_profile_id,p_opportunity_id,p_decision,'active',p_customer_id,v_profile_id)
  ON CONFLICT(profile_id,opportunity_id) DO UPDATE SET decision=EXCLUDED.decision,status='active',
    selected_customer_id=EXCLUDED.selected_customer_id,decided_by=EXCLUDED.decided_by,decided_at=clock_timestamp(),reopened_at=NULL
  RETURNING id INTO v_decision_id;

  IF p_decision='personal_lock' THEN
    INSERT INTO public.personal_slot_locks(profile_id,opportunity_id,start_at,end_at,reason,active)
    VALUES(v_profile_id,p_opportunity_id,
      ((v_opportunity.opportunity_date+v_opportunity.opportunity_start) AT TIME ZONE 'Asia/Jerusalem'),
      ((v_opportunity.opportunity_date+coalesce(v_opportunity.opportunity_end,v_opportunity.opportunity_start)) AT TIME ZONE 'Asia/Jerusalem'),
      'owner_personal_use',true)
    RETURNING id INTO v_lock_id;
    UPDATE public.availability_offers SET status='withdrawn',withdrawn_at=clock_timestamp(),failed_reason='slot_locked'
    WHERE profile_id=v_profile_id AND opportunity_id=p_opportunity_id AND status='offered';
  ELSE
    UPDATE public.personal_slot_locks SET active=false,reopened_at=clock_timestamp()
    WHERE profile_id=v_profile_id AND opportunity_id=p_opportunity_id AND active=true;
  END IF;

  UPDATE public.smart_fill_opportunities
  SET opportunity_status=CASE WHEN p_decision='personal_lock' THEN 'dismissed' ELSE 'identified' END,
      updated_at=clock_timestamp()
  WHERE id=p_opportunity_id AND profile_id=v_profile_id;

  UPDATE public.notification_center_items n SET operational_status='resolved',is_read=true,resolved_at=clock_timestamp(),resolution_type='completed'
  WHERE n.profile_id=v_profile_id AND n.event_type='appointment_cancelled'
    AND EXISTS (
      SELECT 1 FROM public.appointments a
      WHERE a.profile_id=v_profile_id AND a.id::text=n.event_identity
        AND (a.start_time AT TIME ZONE 'Asia/Jerusalem')::date=v_opportunity.opportunity_date
        AND (a.start_time AT TIME ZONE 'Asia/Jerusalem')::time=v_opportunity.opportunity_start
    );

  RETURN QUERY SELECT v_decision_id,'OK'::text,v_lock_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_reopen_cancelled_slot(p_opportunity_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_profile_id uuid:=phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.personal_slot_locks SET active=false,reopened_at=clock_timestamp()
  WHERE profile_id=v_profile_id AND opportunity_id=p_opportunity_id AND active=true;
  UPDATE public.cancellation_slot_decisions SET decision='reopened',status='reopened',reopened_at=clock_timestamp()
  WHERE profile_id=v_profile_id AND opportunity_id=p_opportunity_id;
  UPDATE public.smart_fill_opportunities SET opportunity_status='identified',updated_at=clock_timestamp()
  WHERE profile_id=v_profile_id AND id=p_opportunity_id;
  RETURN true;
END;
$function$;

COMMIT;
