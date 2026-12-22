-- Additive booking growth engine. No external provider activation.

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_business_type_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_business_type_check
  CHECK (business_type IN ('barber', 'beauty', 'trainer'));

CREATE TABLE IF NOT EXISTS public.booking_requests (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  service_id uuid,
  session_id uuid,
  customer_name text NOT NULL CHECK (char_length(btrim(customer_name)) BETWEEN 1 AND 80),
  customer_phone text NOT NULL,
  preferred_dates date[] NOT NULL DEFAULT '{}'::date[],
  preferred_start time,
  preferred_end time,
  communication_preference text NOT NULL DEFAULT 'whatsapp'
    CHECK (communication_preference IN ('whatsapp', 'phone', 'email')),
  consent_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'withdrawn', 'fulfilled', 'expired')),
  management_token_hash text NOT NULL CHECK (management_token_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  expires_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT booking_requests_profile_service_fkey
    FOREIGN KEY (profile_id, service_id) REFERENCES public.services(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT booking_requests_profile_session_fkey
    FOREIGN KEY (profile_id, session_id) REFERENCES public.trainer_sessions(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT,
  CONSTRAINT booking_requests_time_range_check
    CHECK (preferred_start IS NULL OR preferred_end IS NULL OR preferred_end >= preferred_start)
);

CREATE TABLE IF NOT EXISTS public.smart_fill_opportunities (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_type text NOT NULL CHECK (opportunity_type IN ('cancelled_slot', 'low_occupancy', 'unmet_demand', 'returning_customer')),
  service_id uuid,
  session_id uuid,
  opportunity_date date,
  opportunity_start time,
  opportunity_end time,
  opportunity_status text NOT NULL DEFAULT 'identified'
    CHECK (opportunity_status IN ('identified', 'viewed', 'previewed', 'link_opened', 'booked', 'completed', 'dismissed')),
  estimated_value numeric CHECK (estimated_value IS NULL OR estimated_value >= 0),
  eligible_customer_ids uuid[] NOT NULL DEFAULT '{}'::uuid[],
  demand_count integer NOT NULL DEFAULT 0 CHECK (demand_count >= 0),
  explanation text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.growth_offer_links (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid NOT NULL REFERENCES public.smart_fill_opportunities(id) ON DELETE CASCADE,
  customer_id uuid,
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  booking_completed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  CONSTRAINT growth_offer_profile_customer_fkey
    FOREIGN KEY (profile_id, customer_id) REFERENCES public.customers(profile_id, id)
    ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS public.growth_events (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid,
  event_type text NOT NULL CHECK (event_type IN (
    'recommendation_generated', 'recommendation_viewed', 'message_preview_prepared',
    'whatsapp_link_opened', 'booking_link_visited', 'booking_completed', 'service_completed'
  )),
  booking_id uuid,
  attributed_offer_id uuid,
  estimated_value numeric CHECK (estimated_value IS NULL OR estimated_value >= 0),
  actual_value numeric CHECK (actual_value IS NULL OR actual_value >= 0),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE (profile_id, opportunity_id, event_type)
);

CREATE TABLE IF NOT EXISTS public.communication_preferences (
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL,
  whatsapp_consent boolean NOT NULL DEFAULT false,
  phone_consent boolean NOT NULL DEFAULT false,
  consent_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  PRIMARY KEY (profile_id, customer_id),
  FOREIGN KEY (profile_id, customer_id) REFERENCES public.customers(profile_id, id)
    ON UPDATE RESTRICT ON DELETE CASCADE
);

ALTER TABLE public.booking_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.smart_fill_opportunities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.growth_offer_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.growth_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.communication_preferences ENABLE ROW LEVEL SECURITY;

CREATE POLICY booking_growth_executor_all ON public.booking_requests
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY smart_fill_executor_all ON public.smart_fill_opportunities
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY growth_offer_executor_all ON public.growth_offer_links
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY growth_events_executor_all ON public.growth_events
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
CREATE POLICY communication_executor_all ON public.communication_preferences
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);

REVOKE ALL ON TABLE public.booking_requests, public.smart_fill_opportunities,
  public.growth_offer_links, public.growth_events, public.communication_preferences
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.booking_requests,
  public.smart_fill_opportunities, public.growth_offer_links,
  public.growth_events, public.communication_preferences TO booking_executor;

CREATE OR REPLACE FUNCTION phase2_private.guard_booking_growth_writes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM phase2_private.pilot_control WHERE singleton AND writes_enabled) THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='Pilot writes are disabled';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER phase2b_pilot_write_gate_booking_requests
  BEFORE INSERT OR UPDATE OR DELETE ON public.booking_requests
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_smart_fill
  BEFORE INSERT OR UPDATE OR DELETE ON public.smart_fill_opportunities
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_offer_links
  BEFORE INSERT OR UPDATE OR DELETE ON public.growth_offer_links
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_growth_events
  BEFORE INSERT OR UPDATE OR DELETE ON public.growth_events
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE OR REPLACE FUNCTION public.growth_capture_request(
  p_slug text,
  p_service_id uuid,
  p_session_id uuid,
  p_customer_name text,
  p_customer_phone text,
  p_preferred_dates date[],
  p_preferred_start time,
  p_preferred_end time,
  p_communication_preference text,
  p_management_token text,
  p_consent boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_request_id uuid;
  v_phone text;
  v_dates date[];
  v_token_hash text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM phase2_private.pilot_control WHERE singleton AND writes_enabled) THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='Pilot writes are disabled';
  END IF;
  IF p_slug IS NULL OR p_customer_name IS NULL OR char_length(btrim(p_customer_name)) NOT BETWEEN 1 AND 80
     OR p_consent IS DISTINCT FROM true OR p_management_token IS NULL
     OR p_management_token !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid booking request';
  END IF;
  v_phone := regexp_replace(btrim(p_customer_phone), '[^0-9+]', '', 'g');
  IF v_phone ~ '^05[0-9]{8}$' THEN v_phone := '+972' || substring(v_phone from 2); END IF;
  IF v_phone !~ '^\+9725[0-9]{8}$' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Israeli mobile phone required';
  END IF;
  SELECT id INTO v_profile_id FROM public.profiles
  WHERE slug = lower(btrim(p_slug)) AND business_status = 'active';
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Business not found'; END IF;

  IF p_service_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.services WHERE profile_id = v_profile_id AND id = p_service_id AND is_active
  ) THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Service not found'; END IF;
  IF p_session_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.trainer_sessions
    WHERE profile_id = v_profile_id AND id = p_session_id
  ) THEN RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Class not found'; END IF;

  v_dates := coalesce(p_preferred_dates, '{}'::date[]);
  IF cardinality(v_dates) > 14 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Too many preferred dates';
  END IF;
  v_token_hash := lower(p_management_token);

  INSERT INTO public.booking_requests(
    profile_id, service_id, session_id, customer_name, customer_phone,
    preferred_dates, preferred_start, preferred_end, communication_preference,
    consent_at, management_token_hash, expires_at
  )
  SELECT v_profile_id, p_service_id, p_session_id, btrim(p_customer_name), v_phone,
         v_dates, p_preferred_start, p_preferred_end,
         CASE WHEN p_communication_preference IN ('whatsapp','phone','email') THEN p_communication_preference ELSE 'whatsapp' END,
         pg_catalog.clock_timestamp(), v_token_hash,
         pg_catalog.clock_timestamp() + interval '30 days'
  WHERE NOT EXISTS (
    SELECT 1 FROM public.booking_requests r
    WHERE r.profile_id = v_profile_id AND r.management_token_hash = v_token_hash
      AND r.status = 'open'
  )
  RETURNING id INTO v_request_id;
  RETURN v_request_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_list_requests()
RETURNS TABLE(
  request_id uuid, service_id uuid, session_id uuid, customer_name text,
  customer_phone text, preferred_dates date[], preferred_start time,
  preferred_end time, communication_preference text, status text,
  expires_at timestamptz, created_at timestamptz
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
  SELECT r.id, r.service_id, r.session_id, r.customer_name, r.customer_phone,
         r.preferred_dates, r.preferred_start, r.preferred_end,
         r.communication_preference, r.status, r.expires_at, r.created_at
  FROM public.booking_requests r
  WHERE r.profile_id = v_profile_id
  ORDER BY r.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_withdraw_request(p_request_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.booking_requests SET status='withdrawn', updated_at=clock_timestamp()
  WHERE id=p_request_id AND profile_id=v_profile_id;
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_generate_opportunities(
  p_from date,
  p_through date
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_created integer := 0;
  v_cancelled record;
  v_request record;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_from IS NULL OR p_through IS NULL OR p_through < p_from THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid opportunity range';
  END IF;

  FOR v_cancelled IN
    SELECT a.id, a.service_id, a.start_time, a.end_time
    FROM public.appointments a
    WHERE a.profile_id=v_profile_id AND a.status='cancelled'
      AND (a.start_time AT TIME ZONE 'Asia/Jerusalem')::date BETWEEN p_from AND p_through
      AND NOT EXISTS (
        SELECT 1 FROM public.smart_fill_opportunities o
        WHERE o.profile_id=v_profile_id AND o.opportunity_type='cancelled_slot'
          AND o.opportunity_date=(a.start_time AT TIME ZONE 'Asia/Jerusalem')::date
          AND o.opportunity_start=(a.start_time AT TIME ZONE 'Asia/Jerusalem')::time
      )
  LOOP
    INSERT INTO public.smart_fill_opportunities(
      profile_id, opportunity_type, service_id, opportunity_date,
      opportunity_start, opportunity_end, estimated_value, demand_count, explanation
    )
    SELECT v_profile_id, 'cancelled_slot', v_cancelled.service_id,
           (v_cancelled.start_time AT TIME ZONE 'Asia/Jerusalem')::date,
           (v_cancelled.start_time AT TIME ZONE 'Asia/Jerusalem')::time,
           (v_cancelled.end_time AT TIME ZONE 'Asia/Jerusalem')::time,
           s.price,
           (SELECT count(*) FROM public.booking_requests r WHERE r.profile_id=v_profile_id AND r.status='open'
              AND r.service_id=v_cancelled.service_id),
           'Released from a confirmed customer cancellation; available slot must be revalidated.'
    FROM public.services s WHERE s.profile_id=v_profile_id AND s.id=v_cancelled.service_id;
    v_created := v_created + 1;
  END LOOP;

  FOR v_request IN
    SELECT r.service_id, count(*) demand_count
    FROM public.booking_requests r
    WHERE r.profile_id=v_profile_id AND r.status='open'
      AND r.created_at >= pg_catalog.clock_timestamp()-interval '30 days'
    GROUP BY r.service_id
  LOOP
    INSERT INTO public.smart_fill_opportunities(
      profile_id, opportunity_type, service_id, demand_count, explanation
    )
    VALUES (
      v_profile_id, 'unmet_demand', v_request.service_id, v_request.demand_count,
      'Customer requests could not be matched to a suitable available booking.'
    );
    v_created := v_created + 1;
  END LOOP;

  INSERT INTO public.growth_events(profile_id, event_type)
  SELECT v_profile_id, 'recommendation_generated'
  WHERE v_created > 0
  ON CONFLICT DO NOTHING;
  RETURN v_created;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_list_opportunities()
RETURNS TABLE(
  opportunity_id uuid, opportunity_type text, service_id uuid, session_id uuid,
  opportunity_date date, opportunity_start time, opportunity_end time,
  opportunity_status text, estimated_value numeric, eligible_customer_ids uuid[],
  demand_count integer, explanation text, created_at timestamptz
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
  SELECT o.id,o.opportunity_type,o.service_id,o.session_id,o.opportunity_date,
         o.opportunity_start,o.opportunity_end,o.opportunity_status,o.estimated_value,
         o.eligible_customer_ids,o.demand_count,o.explanation,o.created_at
  FROM public.smart_fill_opportunities o
  WHERE o.profile_id=v_profile_id
  ORDER BY o.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_mark_event(
  p_opportunity_id uuid,
  p_event_type text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_event_type NOT IN ('recommendation_viewed','message_preview_prepared','whatsapp_link_opened','booking_link_visited','booking_completed','service_completed') THEN
    RETURN false;
  END IF;
  INSERT INTO public.growth_events(profile_id, opportunity_id, event_type)
  SELECT v_profile_id, p_opportunity_id, p_event_type
  WHERE EXISTS (SELECT 1 FROM public.smart_fill_opportunities WHERE id=p_opportunity_id AND profile_id=v_profile_id)
  ON CONFLICT DO NOTHING;
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_create_offer(
  p_opportunity_id uuid,
  p_customer_id uuid,
  p_token_hash text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_offer_id uuid;
  v_opportunity public.smart_fill_opportunities%ROWTYPE;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid offer token';
  END IF;
  SELECT * INTO v_opportunity FROM public.smart_fill_opportunities
  WHERE id=p_opportunity_id AND profile_id=v_profile_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Opportunity not found'; END IF;
  IF p_customer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.customers WHERE id=p_customer_id AND profile_id=v_profile_id
  ) THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Customer not found'; END IF;

  INSERT INTO public.growth_offer_links(profile_id, opportunity_id, customer_id, token_hash, expires_at)
  VALUES(v_profile_id, p_opportunity_id, p_customer_id, lower(p_token_hash), clock_timestamp()+interval '7 days')
  RETURNING id INTO v_offer_id;

  UPDATE public.smart_fill_opportunities SET opportunity_status='previewed', updated_at=clock_timestamp()
  WHERE id=p_opportunity_id;
  PERFORM public.growth_owner_mark_event(p_opportunity_id, 'message_preview_prepared');
  RETURN v_offer_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_public_validate_offer(p_token_hash text)
RETURNS TABLE(
  opportunity_id uuid,
  opportunity_type text,
  service_id uuid,
  session_id uuid,
  opportunity_date date,
  opportunity_start time,
  opportunity_end time,
  expires_at timestamptz,
  business_name text,
  business_slug text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN; END IF;
  RETURN QUERY
  SELECT o.id,o.opportunity_type,o.service_id,o.session_id,o.opportunity_date,
         o.opportunity_start,o.opportunity_end,l.expires_at,p.business_name,p.slug
  FROM public.growth_offer_links l
  JOIN public.smart_fill_opportunities o ON o.id=l.opportunity_id AND o.profile_id=l.profile_id
  JOIN public.profiles p ON p.id=l.profile_id
  WHERE l.token_hash=lower(p_token_hash) AND l.used_at IS NULL
    AND l.expires_at>clock_timestamp();
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_public_withdraw_request(p_token_hash text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_request_id uuid;
BEGIN
  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN false; END IF;
  UPDATE public.booking_requests
  SET status='withdrawn', updated_at=clock_timestamp()
  WHERE management_token_hash=lower(p_token_hash) AND status='open'
  RETURNING id INTO v_request_id;
  RETURN v_request_id IS NOT NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public.growth_owner_mark_event(uuid,text),
  public.growth_owner_create_offer(uuid,uuid,text)
  FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.growth_public_validate_offer(text),
  public.growth_public_withdraw_request(text)
  FROM PUBLIC, authenticated, booking_api, service_role;

GRANT EXECUTE ON FUNCTION public.growth_owner_mark_event(uuid,text),
  public.growth_owner_create_offer(uuid,uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.growth_public_validate_offer(text),
  public.growth_public_withdraw_request(text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.growth_capture_request(text,uuid,uuid,text,text,date[],time,time,text,text,boolean)
  FROM PUBLIC, anon, authenticated, service_role, booking_api;
REVOKE ALL ON FUNCTION public.growth_owner_list_requests() FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.growth_owner_withdraw_request(uuid),
  public.growth_owner_generate_opportunities(date,date), public.growth_owner_list_opportunities()
  FROM PUBLIC, anon, booking_api, service_role;

GRANT EXECUTE ON FUNCTION public.growth_capture_request(text,uuid,uuid,text,text,date[],time,time,text,text,boolean)
  TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.growth_owner_list_requests() TO authenticated;
GRANT EXECUTE ON FUNCTION public.growth_owner_withdraw_request(uuid),
  public.growth_owner_generate_opportunities(date,date), public.growth_owner_list_opportunities()
  TO authenticated;
