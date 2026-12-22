-- Additive Smart Growth action history and recommendation state.

ALTER TABLE public.smart_fill_opportunities
  ADD COLUMN IF NOT EXISTS priority text NOT NULL DEFAULT 'medium'
    CHECK (priority IN ('low','medium','high')),
  ADD COLUMN IF NOT EXISTS recommendation_reason text,
  ADD COLUMN IF NOT EXISTS supporting_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS snoozed_until timestamptz,
  ADD COLUMN IF NOT EXISTS dismissed_at timestamptz,
  ADD COLUMN IF NOT EXISTS completed_at timestamptz,
  ADD COLUMN IF NOT EXISTS completed_by uuid;

CREATE TABLE IF NOT EXISTS public.smart_growth_actions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid NOT NULL REFERENCES public.smart_fill_opportunities(id) ON DELETE CASCADE,
  action_type text NOT NULL CHECK (action_type IN (
    'viewed','calendar_opened','customers_opened','class_opened','message_prepared',
    'whatsapp_opened','offer_created','snoozed','dismissed','completed'
  )),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','snoozed','dismissed','completed')),
  snoozed_until timestamptz,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id, opportunity_id, action_type)
);

ALTER TABLE public.smart_growth_actions ENABLE ROW LEVEL SECURITY;
CREATE POLICY smart_growth_actions_executor_all ON public.smart_growth_actions
  FOR ALL TO booking_executor USING (true) WITH CHECK (true);
REVOKE ALL ON TABLE public.smart_growth_actions
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.smart_growth_actions TO booking_executor;

CREATE INDEX IF NOT EXISTS smart_fill_profile_status_idx
  ON public.smart_fill_opportunities(profile_id, opportunity_status, expires_at);
CREATE TRIGGER phase2b_pilot_write_gate_smart_growth_actions
  BEFORE INSERT OR UPDATE OR DELETE ON public.smart_growth_actions
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE INDEX IF NOT EXISTS smart_growth_actions_profile_updated_idx
  ON public.smart_growth_actions(profile_id, updated_at DESC);

CREATE OR REPLACE FUNCTION public.growth_owner_set_action(
  p_opportunity_id uuid,
  p_action_type text,
  p_status text,
  p_snoozed_until timestamptz DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_opportunity public.smart_fill_opportunities%ROWTYPE;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF p_action_type NOT IN ('viewed','calendar_opened','customers_opened','class_opened','message_prepared','whatsapp_opened','offer_created','snoozed','dismissed','completed')
     OR p_status NOT IN ('open','snoozed','dismissed','completed') THEN
    RETURN false;
  END IF;
  IF p_status='snoozed' AND (p_snoozed_until IS NULL OR p_snoozed_until <= clock_timestamp()) THEN
    RETURN false;
  END IF;
  SELECT * INTO v_opportunity FROM public.smart_fill_opportunities
  WHERE id=p_opportunity_id AND profile_id=v_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Opportunity not found'; END IF;

  INSERT INTO public.smart_growth_actions(profile_id, opportunity_id, action_type, status, snoozed_until)
  VALUES(v_profile_id,p_opportunity_id,p_action_type,p_status,p_snoozed_until)
  ON CONFLICT(profile_id,opportunity_id,action_type)
  DO UPDATE SET status=EXCLUDED.status, snoozed_until=EXCLUDED.snoozed_until,
                updated_at=clock_timestamp();

  UPDATE public.smart_fill_opportunities
  SET opportunity_status=CASE
        WHEN p_status='dismissed' THEN 'dismissed'
        WHEN p_status='completed' THEN 'completed'
        ELSE opportunity_status
      END,
      snoozed_until=CASE WHEN p_status='snoozed' THEN p_snoozed_until ELSE snoozed_until END,
      dismissed_at=CASE WHEN p_status='dismissed' THEN clock_timestamp() ELSE dismissed_at END,
      completed_at=CASE WHEN p_status='completed' THEN clock_timestamp() ELSE completed_at END,
      completed_by=CASE WHEN p_status='completed' THEN v_profile_id ELSE completed_by END,
      updated_at=clock_timestamp()
  WHERE id=p_opportunity_id AND profile_id=v_profile_id;
  RETURN true;
END;
$function$;

CREATE OR REPLACE FUNCTION public.growth_owner_list_actions()
RETURNS TABLE(
  action_id uuid, opportunity_id uuid, action_type text, status text,
  snoozed_until timestamptz, metadata jsonb, created_at timestamptz,
  updated_at timestamptz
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
  SELECT a.id,a.opportunity_id,a.action_type,a.status,a.snoozed_until,
         a.metadata,a.created_at,a.updated_at
  FROM public.smart_growth_actions a
  WHERE a.profile_id=v_profile_id
  ORDER BY a.updated_at DESC;
END;
$function$;

REVOKE ALL ON FUNCTION public.growth_owner_set_action(uuid,text,text,timestamptz),
  public.growth_owner_list_actions()
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.growth_owner_set_action(uuid,text,text,timestamptz)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.growth_owner_list_actions()
  TO authenticated;
