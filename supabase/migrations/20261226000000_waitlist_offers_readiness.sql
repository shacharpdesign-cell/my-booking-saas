-- Additive waitlist, secure availability offers, business readiness and reporting foundations.
-- Reuses existing booking_requests, smart_fill_opportunities and appointment services.

BEGIN;

ALTER TABLE public.booking_requests
  ADD COLUMN IF NOT EXISTS industry_type text,
  ADD COLUMN IF NOT EXISTS flexible_dates boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS offer_consent boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS withdrawn_at timestamptz,
  ADD COLUMN IF NOT EXISTS offered_at timestamptz,
  ADD COLUMN IF NOT EXISTS accepted_at timestamptz,
  ADD COLUMN IF NOT EXISTS expired_at timestamptz;

ALTER TABLE public.booking_requests
  DROP CONSTRAINT IF EXISTS booking_requests_status_check;
ALTER TABLE public.booking_requests
  ADD CONSTRAINT booking_requests_status_check
  CHECK (status IN ('open','offered','accepted','withdrawn','fulfilled','expired'));

ALTER TABLE public.booking_requests
  DROP CONSTRAINT IF EXISTS booking_requests_industry_type_check;
ALTER TABLE public.booking_requests
  ADD CONSTRAINT booking_requests_industry_type_check
  CHECK (industry_type IS NULL OR industry_type IN ('barber','beauty','wellness','trainer'));

CREATE OR REPLACE FUNCTION public.guard_waitlist_request_consent()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  IF TG_OP='INSERT' THEN
    NEW.offer_consent := false;
  END IF;
  SELECT business_type INTO NEW.industry_type FROM public.profiles WHERE id=NEW.profile_id;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS waitlist_request_consent_guard ON public.booking_requests;
CREATE TRIGGER waitlist_request_consent_guard
  BEFORE INSERT OR UPDATE ON public.booking_requests
  FOR EACH ROW EXECUTE FUNCTION public.guard_waitlist_request_consent();

CREATE OR REPLACE FUNCTION public.growth_capture_request_with_offer_consent(
  p_slug text,p_service_id uuid,p_session_id uuid,p_customer_name text,p_customer_phone text,
  p_preferred_dates date[],p_preferred_start time,p_preferred_end time,
  p_communication_preference text,p_management_token text,p_consent boolean,p_offer_consent boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_request_id uuid;
BEGIN
  IF p_consent IS DISTINCT FROM true THEN
    RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Demand consent required';
  END IF;
  IF p_offer_consent IS NOT TRUE THEN
    p_offer_consent := false;
  END IF;
  v_request_id := public.growth_capture_request(
    p_slug,p_service_id,p_session_id,p_customer_name,p_customer_phone,
    p_preferred_dates,p_preferred_start,p_preferred_end,p_communication_preference,
    p_management_token,p_consent
  );
  IF v_request_id IS NOT NULL THEN
    UPDATE public.booking_requests
    SET offer_consent=p_offer_consent,
        industry_type=(SELECT business_type FROM public.profiles WHERE id=profile_id),
        updated_at=clock_timestamp()
    WHERE id=v_request_id;
  END IF;
  RETURN v_request_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.growth_capture_request_with_offer_consent(text,uuid,uuid,text,text,date[],time,time,text,text,boolean,boolean)
  FROM PUBLIC, anon, authenticated, service_role, booking_api;
GRANT EXECUTE ON FUNCTION public.growth_capture_request_with_offer_consent(text,uuid,uuid,text,text,date[],time,time,text,text,boolean,boolean)
  TO anon, authenticated;

CREATE TABLE IF NOT EXISTS public.availability_offers (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  waitlist_request_id uuid NOT NULL REFERENCES public.booking_requests(id) ON DELETE CASCADE,
  opportunity_id uuid REFERENCES public.smart_fill_opportunities(id) ON DELETE SET NULL,
  service_id uuid,
  session_id uuid,
  appointment_date date,
  appointment_start time,
  appointment_end time,
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  status text NOT NULL DEFAULT 'offered' CHECK (status IN ('offered','accepted','expired','withdrawn','replaced','failed')),
  expires_at timestamptz NOT NULL,
  accepted_appointment_id uuid REFERENCES public.appointments(id) ON DELETE SET NULL,
  accepted_registration_id uuid REFERENCES public.trainer_registrations(id) ON DELETE SET NULL,
  accepted_at timestamptz,
  withdrawn_at timestamptz,
  failed_reason text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE public.availability_offers
  ADD COLUMN IF NOT EXISTS accepted_registration_id uuid REFERENCES public.trainer_registrations(id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS public.business_readiness (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  required_issues jsonb NOT NULL DEFAULT '[]'::jsonb,
  optional_issues jsonb NOT NULL DEFAULT '[]'::jsonb,
  readiness_status text NOT NULL DEFAULT 'incomplete' CHECK (readiness_status IN ('incomplete','configured','live_candidate')),
  live_customer_ready boolean NOT NULL DEFAULT false,
  assessed_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.waitlist_offer_actions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  offer_id uuid NOT NULL REFERENCES public.availability_offers(id) ON DELETE CASCADE,
  action_type text NOT NULL CHECK (action_type IN ('offered','approved','dismissed','postponed','accepted','expired','withdrawn','failed')),
  action_by uuid,
  reason text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

ALTER TABLE public.availability_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_readiness ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.waitlist_offer_actions ENABLE ROW LEVEL SECURITY;

CREATE POLICY availability_offers_owner ON public.availability_offers
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY readiness_owner ON public.business_readiness
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY waitlist_actions_owner ON public.waitlist_offer_actions
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());

REVOKE ALL ON TABLE public.availability_offers, public.business_readiness, public.waitlist_offer_actions
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.availability_offers,
  public.business_readiness, public.waitlist_offer_actions TO authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.availability_offers,
  public.waitlist_offer_actions TO booking_api;
GRANT SELECT, INSERT, UPDATE ON TABLE public.business_readiness TO booking_api;

CREATE INDEX IF NOT EXISTS availability_offers_tenant_status_idx
  ON public.availability_offers(profile_id,status,expires_at);
CREATE INDEX IF NOT EXISTS booking_requests_waitlist_tenant_status_idx
  ON public.booking_requests(profile_id,status,expires_at,offered_at);
CREATE INDEX IF NOT EXISTS waitlist_offer_actions_offer_created_idx
  ON public.waitlist_offer_actions(offer_id,created_at DESC);

CREATE TRIGGER phase2b_pilot_write_gate_availability_offers
  BEFORE INSERT OR UPDATE OR DELETE ON public.availability_offers
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_business_readiness
  BEFORE INSERT OR UPDATE OR DELETE ON public.business_readiness
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_waitlist_actions
  BEFORE INSERT OR UPDATE OR DELETE ON public.waitlist_offer_actions
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE OR REPLACE FUNCTION public.owner_assess_business_readiness()
RETURNS TABLE(status text, live_customer_ready boolean, required_issues jsonb, optional_issues jsonb)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_profile public.profiles%ROWTYPE;
  v_required jsonb := '[]'::jsonb;
  v_optional jsonb := '[]'::jsonb;
  v_status text;
  v_live_ready boolean := false;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id=v_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Business not found'; END IF;

  IF btrim(coalesce(v_profile.business_name,''))='' THEN v_required:=v_required||jsonb_build_object('code','missing_business_name','label','שם העסק חסר'); END IF;
  IF btrim(coalesce(v_profile.address,''))='' THEN v_optional:=v_optional||jsonb_build_object('code','missing_address','label','כתובת הניווט אינה מוגדרת'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.services s WHERE s.profile_id=v_profile_id AND s.is_active) THEN v_required:=v_required||jsonb_build_object('code','missing_active_services','label','אין שירותים או טיפולים פעילים'); END IF;
  IF EXISTS (SELECT 1 FROM public.services s WHERE s.profile_id=v_profile_id AND (s.duration_minutes IS NULL OR s.duration_minutes<=0)) THEN v_required:=v_required||jsonb_build_object('code','invalid_service_duration','label','משך שירות או טיפול אינו תקין'); END IF;
  IF v_profile.weekly_hours IS NULL OR jsonb_typeof(v_profile.weekly_hours)!='object' THEN v_required:=v_required||jsonb_build_object('code','missing_working_hours','label','שעות פעילות חסרות'); END IF;
  IF v_profile.business_type='trainer' AND NOT EXISTS (SELECT 1 FROM public.trainer_sessions s WHERE s.profile_id=v_profile_id AND s.session_status='scheduled') THEN v_required:=v_required||jsonb_build_object('code','missing_fitness_schedule','label','אין שיעור קבוע עתידי'); END IF;
  IF v_profile.business_status IS DISTINCT FROM 'active' THEN v_required:=v_required||jsonb_build_object('code','business_not_active','label','העסק אינו פעיל להצגה ציבורית'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.booking_policies p WHERE p.profile_id=v_profile_id) THEN v_optional:=v_optional||jsonb_build_object('code','booking_policy_optional','label','מדיניות הזמנה אינה מוגדרת במלואה'); END IF;

  v_status:=CASE WHEN jsonb_array_length(v_required)=0 THEN 'configured' ELSE 'incomplete' END;
  v_live_ready:=v_status='configured';

  INSERT INTO public.business_readiness(profile_id,required_issues,optional_issues,readiness_status,live_customer_ready,assessed_at,updated_at)
  VALUES(v_profile_id,v_required,v_optional,v_status,v_live_ready,clock_timestamp(),clock_timestamp())
  ON CONFLICT(profile_id) DO UPDATE SET required_issues=EXCLUDED.required_issues,optional_issues=EXCLUDED.optional_issues,
    readiness_status=EXCLUDED.readiness_status,live_customer_ready=EXCLUDED.live_customer_ready,
    assessed_at=EXCLUDED.assessed_at,updated_at=EXCLUDED.updated_at;

  RETURN QUERY SELECT v_status,v_live_ready,v_required,v_optional;
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_waitlist_list(p_status text DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS TABLE(
  request_id uuid, customer_name text, preferred_dates date[], preferred_start time, preferred_end time,
  communication_preference text, status text, offered_at timestamptz, expires_at timestamptz,
  service_id uuid, session_id uuid, industry_type text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  RETURN QUERY
  SELECT r.id,r.customer_name,r.preferred_dates,r.preferred_start,r.preferred_end,
         r.communication_preference,r.status,r.offered_at,r.expires_at,r.service_id,r.session_id,r.industry_type
  FROM public.booking_requests r
  WHERE r.profile_id=v_profile_id
    AND (p_status IS NULL OR p_status='' OR r.status=p_status)
  ORDER BY r.created_at DESC
  LIMIT GREATEST(1,LEAST(COALESCE(p_limit,50),200));
END;
$function$;

REVOKE ALL ON FUNCTION public.owner_assess_business_readiness(),public.owner_waitlist_list(text,integer)
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.owner_assess_business_readiness(),public.owner_waitlist_list(text,integer)
  TO authenticated;
CREATE OR REPLACE FUNCTION public.growth_withdraw_request(p_management_token_hash text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  IF p_management_token_hash IS NULL OR p_management_token_hash !~ '^[0-9a-f]{64}$' THEN
    RETURN false;
  END IF;
  UPDATE public.booking_requests
  SET status='withdrawn',withdrawn_at=clock_timestamp(),offer_consent=false,updated_at=clock_timestamp()
  WHERE management_token_hash=lower(p_management_token_hash)
    AND status IN ('open','offered');
  RETURN FOUND;
END;
$function$;
REVOKE ALL ON FUNCTION public.growth_withdraw_request(text)
  FROM PUBLIC, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.growth_withdraw_request(text) TO booking_api;

CREATE OR REPLACE FUNCTION public.growth_public_withdraw_request(p_token_hash text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  RETURN public.growth_withdraw_request(p_token_hash);
END;
$function$;
REVOKE ALL ON FUNCTION public.growth_public_withdraw_request(text)
  FROM PUBLIC, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.growth_public_withdraw_request(text)
  TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.owner_create_availability_offer(
  p_waitlist_request_id uuid,
  p_opportunity_id uuid,
  p_token_hash text,
  p_service_id uuid DEFAULT NULL,
  p_session_id uuid DEFAULT NULL,
  p_appointment_date date DEFAULT NULL,
  p_appointment_start time DEFAULT NULL,
  p_appointment_end time DEFAULT NULL,
  p_expires_at timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_request public.booking_requests%ROWTYPE;
  v_offer_id uuid;
  v_expiry timestamptz;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid offer token';
  END IF;
  SELECT * INTO v_request FROM public.booking_requests
  WHERE id=p_waitlist_request_id AND profile_id=v_profile_id AND status='open' AND offer_consent=true;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Waitlist request unavailable'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.smart_fill_opportunities o
    WHERE o.id=p_opportunity_id AND o.profile_id=v_profile_id
      AND o.opportunity_status NOT IN ('completed','dismissed')
  ) THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Opportunity unavailable'; END IF;

  v_expiry:=coalesce(p_expires_at,clock_timestamp()+interval '48 hours');
  IF v_expiry<=clock_timestamp() THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Offer expiration invalid'; END IF;

  INSERT INTO public.availability_offers(profile_id,waitlist_request_id,opportunity_id,service_id,session_id,
    appointment_date,appointment_start,appointment_end,token_hash,expires_at)
  VALUES(v_profile_id,p_waitlist_request_id,p_opportunity_id,p_service_id,p_session_id,
    p_appointment_date,p_appointment_start,p_appointment_end,lower(p_token_hash),v_expiry)
  RETURNING id INTO v_offer_id;

  UPDATE public.booking_requests
  SET status='offered',offered_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE id=p_waitlist_request_id;

  INSERT INTO public.waitlist_offer_actions(profile_id,offer_id,action_type,action_by,metadata)
  VALUES(v_profile_id,v_offer_id,'offered',v_profile_id,jsonb_build_object('opportunity_id',p_opportunity_id));
  RETURN v_offer_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_create_availability_offer(uuid,uuid,text,uuid,uuid,date,time,time,timestamptz)
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.owner_create_availability_offer(uuid,uuid,text,uuid,uuid,date,time,time,timestamptz)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.public_validate_availability_offer(p_token_hash text)
RETURNS TABLE(
  opportunity_id uuid, opportunity_type text, service_id uuid, session_id uuid,
  opportunity_date date, opportunity_start time, opportunity_end time,
  expires_at timestamptz, business_name text, business_slug text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN; END IF;
  RETURN QUERY
  SELECT o.id,coalesce(opportunity.opportunity_type,'unmet_demand'),o.service_id,o.session_id,
         o.appointment_date,o.appointment_start,o.appointment_end,
         o.expires_at,p.business_name,p.slug
  FROM public.availability_offers o
  LEFT JOIN public.smart_fill_opportunities opportunity ON opportunity.id=o.opportunity_id
  JOIN public.profiles p ON p.id=o.profile_id
  WHERE o.token_hash=lower(p_token_hash)
    AND o.status='offered'
    AND o.expires_at>clock_timestamp();
END;
$function$;
REVOKE ALL ON FUNCTION public.public_validate_availability_offer(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.public_validate_availability_offer(text)
  TO anon, authenticated, booking_api;

CREATE OR REPLACE FUNCTION public.public_accept_availability_offer(p_token_hash text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_offer public.availability_offers%ROWTYPE;
  v_request public.booking_requests%ROWTYPE;
  v_profile public.profiles%ROWTYPE;
  v_booking_result text;
  v_appointment_id uuid;
  v_registration_id uuid;
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN 'INVALID_OFFER'; END IF;
  SELECT * INTO v_offer FROM public.availability_offers
  WHERE token_hash=lower(p_token_hash) FOR UPDATE;
  IF NOT FOUND THEN RETURN 'INVALID_OFFER'; END IF;
  IF v_offer.status='accepted' THEN RETURN 'ALREADY_ACCEPTED'; END IF;
  IF v_offer.status IN ('expired','withdrawn','replaced','failed') THEN RETURN 'UNAVAILABLE_OFFER'; END IF;
  IF v_offer.expires_at<=clock_timestamp() THEN
    UPDATE public.availability_offers SET status='expired',updated_at=clock_timestamp() WHERE id=v_offer.id;
    UPDATE public.booking_requests SET expired_at=clock_timestamp(),status='expired',updated_at=clock_timestamp() WHERE id=v_offer.waitlist_request_id;
    RETURN 'EXPIRED_OFFER';
  END IF;

  SELECT * INTO v_request FROM public.booking_requests WHERE id=v_offer.waitlist_request_id;
  IF NOT FOUND OR v_request.status NOT IN ('open','offered') OR v_request.offer_consent IS NOT TRUE THEN RETURN 'UNAVAILABLE_REQUEST'; END IF;
  IF v_offer.service_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.services s WHERE s.profile_id=v_offer.profile_id AND s.id=v_offer.service_id AND s.is_active
  ) THEN RETURN 'SERVICE_UNAVAILABLE'; END IF;
  IF v_offer.appointment_date IS NULL OR v_offer.appointment_start IS NULL OR v_offer.appointment_end IS NULL THEN
    RETURN 'INVALID_OFFER_DETAILS';
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id=v_offer.profile_id;
  IF NOT FOUND OR v_profile.slug IS NULL THEN RETURN 'INVALID_OFFER_DETAILS'; END IF;

  IF v_profile.business_type='trainer' THEN
    IF v_offer.session_id IS NULL THEN RETURN 'INVALID_OFFER_DETAILS'; END IF;
    v_booking_result:=public.trainer_book_session(
      v_profile.slug,v_offer.session_id,v_request.customer_name,
      v_request.customer_phone,p_token_hash
    );
    IF v_booking_result NOT IN ('BOOKED','RESERVED','CREATED') THEN
      RETURN CASE v_booking_result
        WHEN 'SESSION_FULL' THEN 'SESSION_FULL'
        WHEN 'ALREADY_REGISTERED' THEN 'ALREADY_ACCEPTED'
        WHEN 'SESSION_CONFLICT' THEN 'SLOT_CONFLICT'
        ELSE 'BOOKING_FAILED' END;
    END IF;
    SELECT r.id INTO v_registration_id
    FROM phase2_private.trainer_registration_tokens t
    JOIN public.trainer_registrations r ON r.id=t.registration_id
    WHERE t.token_hash=p_token_hash AND r.profile_id=v_offer.profile_id;
  ELSE
    IF v_offer.service_id IS NULL THEN RETURN 'INVALID_OFFER_DETAILS'; END IF;
    v_booking_result:=public.booking_create(
      v_profile.slug,v_offer.service_id,v_offer.appointment_date,v_offer.appointment_start,
      v_request.customer_name,v_request.customer_phone,p_token_hash
    );
    IF v_booking_result NOT IN ('BOOKED','CREATED','BOOKING_CREATED','RESERVED') THEN
      RETURN CASE v_booking_result WHEN 'SLOT_CONFLICT' THEN 'SLOT_CONFLICT' ELSE 'BOOKING_FAILED' END;
    END IF;
    SELECT c.appointment_id INTO v_appointment_id
    FROM phase2_private.appointment_cancellation_tokens c
    JOIN public.appointments a ON a.id=c.appointment_id
    WHERE c.token_hash=p_token_hash AND a.profile_id=v_offer.profile_id
      AND c.expires_at>clock_timestamp();
  END IF;

  IF v_profile.business_type='trainer' THEN
    IF v_registration_id IS NULL THEN
      UPDATE public.availability_offers SET status='failed',failed_reason='Registration not captured',updated_at=clock_timestamp() WHERE id=v_offer.id;
      RETURN 'BOOKING_FAILED';
    END IF;
  ELSE
    IF v_appointment_id IS NULL THEN
      UPDATE public.availability_offers SET status='failed',failed_reason='Appointment not captured',updated_at=clock_timestamp() WHERE id=v_offer.id;
      RETURN 'BOOKING_FAILED';
    END IF;
  END IF;

  UPDATE public.availability_offers
  SET status='accepted',accepted_appointment_id=v_appointment_id,accepted_registration_id=v_registration_id,accepted_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE id=v_offer.id;
  UPDATE public.booking_requests
  SET status='fulfilled',accepted_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE id=v_offer.waitlist_request_id;
  INSERT INTO public.waitlist_offer_actions(profile_id,offer_id,action_type,metadata)
  VALUES(v_offer.profile_id,v_offer.id,'accepted',jsonb_build_object('offer_token_consumed',true));
  RETURN 'ACCEPTED';
END;
$function$;

REVOKE ALL ON FUNCTION public.public_accept_availability_offer(text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.public_accept_availability_offer(text)
  TO anon, authenticated, booking_api;

COMMIT;
