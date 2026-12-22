-- Additive provider-neutral Meta WhatsApp Cloud infrastructure.
-- No external provider is activated. Credential values are never stored in these tables.

ALTER TABLE public.communication_preferences
  ADD COLUMN IF NOT EXISTS operational_consent boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS promotional_consent boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS smart_growth_consent boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS marketing_opt_out boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS consent_source text,
  ADD COLUMN IF NOT EXISTS consent_updated_at timestamptz;

CREATE TABLE IF NOT EXISTS public.whatsapp_connections (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  waba_id text,
  phone_number_id text,
  display_phone_number text,
  status text NOT NULL DEFAULT 'disabled' CHECK (status IN ('disabled','awaiting_setup','connected','disconnected','reauth_required','verification_failed')),
  credential_reference text,
  permission_status jsonb NOT NULL DEFAULT '{}'::jsonb,
  graph_api_version text,
  connected_at timestamptz,
  disconnected_at timestamptz,
  last_verified_at timestamptz,
  reauthorization_required_at timestamptz,
  token_expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.whatsapp_connection_audit (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  action text NOT NULL,
  result text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  actor_user_id uuid,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.whatsapp_embedded_signup_sessions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  state_token_hash text NOT NULL UNIQUE CHECK (state_token_hash ~ '^[0-9a-f]{64}$'),
  nonce_hash text NOT NULL CHECK (nonce_hash ~ '^[0-9a-f]{64}$'),
  redirect_uri text,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','completed','cancelled','failed','expired')),
  waba_id text,
  phone_number_id text,
  code_exchange_status text NOT NULL DEFAULT 'not_started' CHECK (code_exchange_status IN ('not_started','succeeded','failed','disabled')),
  expires_at timestamptz NOT NULL,
  completed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.whatsapp_templates (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  event_type text NOT NULL,
  name text NOT NULL,
  language_code text NOT NULL DEFAULT 'he',
  category text NOT NULL CHECK (category IN ('UTILITY','MARKETING','AUTHENTICATION','UNAVAILABLE')),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','pending','approved','rejected','unavailable')),
  provider_template_id text,
  components jsonb NOT NULL DEFAULT '[]'::jsonb,
  content_preview text,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id,event_type,language_code)
);

CREATE TABLE IF NOT EXISTS public.whatsapp_webhook_events (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  deduplication_key text NOT NULL UNIQUE,
  waba_id text,
  phone_number_id text,
  provider_message_id text,
  event_type text NOT NULL,
  status text,
  payload_hash text NOT NULL,
  tenant_profile_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  processing_status text NOT NULL DEFAULT 'received' CHECK (processing_status IN ('received','processed','ignored','rejected','failed')),
  received_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  processed_at timestamptz,
  error_sanitized text
);

CREATE TABLE IF NOT EXISTS public.whatsapp_usage (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  job_id uuid,
  provider_message_id text,
  channel text NOT NULL DEFAULT 'whatsapp',
  category text NOT NULL,
  template_name text,
  delivery_state text NOT NULL CHECK (delivery_state IN ('queued','submitted','sent','delivered','read','failed','cancelled','skipped')),
  recipient_kind text NOT NULL,
  recipient_reference_hash text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.whatsapp_usage_limits (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  monthly_message_allowance integer NOT NULL DEFAULT 0 CHECK (monthly_message_allowance >= 0),
  allowance_reset_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.whatsapp_smart_growth_actions (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid NOT NULL REFERENCES public.smart_fill_opportunities(id) ON DELETE CASCADE,
  recipient_kind text NOT NULL DEFAULT 'customer',
  recipient_reference text,
  recipient_reference_hash text,
  template_name text,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','approved','queued','submitted','sent','delivered','read','failed','cancelled','skipped','completed')),
  stale_offer_hash text,
  opted_out boolean NOT NULL DEFAULT false,
  provider_message_id text,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id,opportunity_id,recipient_reference_hash)
);

ALTER TABLE public.whatsapp_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_connection_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_embedded_signup_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_webhook_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_usage_limits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.whatsapp_smart_growth_actions ENABLE ROW LEVEL SECURITY;

CREATE POLICY whatsapp_connections_owner ON public.whatsapp_connections
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY whatsapp_connection_audit_owner ON public.whatsapp_connection_audit
  FOR SELECT TO authenticated USING (profile_id=auth.uid());
CREATE POLICY whatsapp_signup_owner ON public.whatsapp_embedded_signup_sessions
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY whatsapp_templates_owner ON public.whatsapp_templates
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY whatsapp_usage_owner ON public.whatsapp_usage
  FOR SELECT TO authenticated USING (profile_id=auth.uid());
CREATE POLICY whatsapp_limits_owner ON public.whatsapp_usage_limits
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY communication_preferences_owner ON public.communication_preferences
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());
CREATE POLICY smart_fill_owner_read ON public.smart_fill_opportunities
  FOR SELECT TO authenticated USING (profile_id=auth.uid());
CREATE POLICY whatsapp_smart_owner ON public.whatsapp_smart_growth_actions
  FOR ALL TO authenticated USING (profile_id=auth.uid()) WITH CHECK (profile_id=auth.uid());

REVOKE ALL ON TABLE public.whatsapp_connections, public.whatsapp_connection_audit,
  public.whatsapp_embedded_signup_sessions, public.whatsapp_templates,
  public.whatsapp_webhook_events, public.whatsapp_usage,
  public.whatsapp_usage_limits, public.whatsapp_smart_growth_actions
  FROM PUBLIC, anon, authenticated, authenticator, booking_api, service_role;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.whatsapp_connections,
  public.whatsapp_connection_audit, public.whatsapp_embedded_signup_sessions,
  public.whatsapp_templates, public.whatsapp_usage_limits,
  public.whatsapp_smart_growth_actions TO authenticated;
GRANT SELECT ON TABLE public.whatsapp_usage TO authenticated;

GRANT SELECT, INSERT, UPDATE ON TABLE public.whatsapp_connections,
  public.whatsapp_connection_audit, public.whatsapp_embedded_signup_sessions,
  public.whatsapp_templates, public.whatsapp_webhook_events,
  public.whatsapp_usage, public.whatsapp_usage_limits,
  public.whatsapp_smart_growth_actions TO booking_api;

CREATE OR REPLACE FUNCTION public.guard_whatsapp_connection_tenant()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  IF OLD.profile_id IS DISTINCT FROM NEW.profile_id THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='WhatsApp connection tenant cannot be reassigned';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS whatsapp_connection_tenant_guard ON public.whatsapp_connections;
CREATE TRIGGER whatsapp_connection_tenant_guard
  BEFORE UPDATE OF profile_id ON public.whatsapp_connections
  FOR EACH ROW EXECUTE FUNCTION public.guard_whatsapp_connection_tenant();

CREATE INDEX IF NOT EXISTS whatsapp_connections_status_idx
  ON public.whatsapp_connections(status,last_verified_at);
CREATE INDEX IF NOT EXISTS whatsapp_signup_profile_expires_idx
  ON public.whatsapp_embedded_signup_sessions(profile_id,status,expires_at);
CREATE INDEX IF NOT EXISTS whatsapp_webhook_tenant_status_idx
  ON public.whatsapp_webhook_events(tenant_profile_id,processing_status,received_at);
CREATE INDEX IF NOT EXISTS whatsapp_usage_profile_created_idx
  ON public.whatsapp_usage(profile_id,created_at DESC);
CREATE INDEX IF NOT EXISTS whatsapp_smart_profile_status_idx
  ON public.whatsapp_smart_growth_actions(profile_id,status,created_at DESC);

CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_connections
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_connections
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_audit
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_connection_audit
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_signup
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_embedded_signup_sessions
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_templates
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_templates
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_webhook
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_webhook_events
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_usage
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_usage
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_limits
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_usage_limits
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();
CREATE TRIGGER phase2b_pilot_write_gate_whatsapp_smart
  BEFORE INSERT OR UPDATE OR DELETE ON public.whatsapp_smart_growth_actions
  FOR EACH ROW EXECUTE FUNCTION phase2_private.guard_booking_growth_writes();

CREATE OR REPLACE FUNCTION public.whatsapp_owner_connection_status()
RETURNS TABLE(
  status text, waba_id text, phone_number_id text, display_phone_number text,
  permission_status jsonb, last_verified_at timestamptz, reauthorization_required_at timestamptz,
  connected_at timestamptz, disconnected_at timestamptz, token_expires_at timestamptz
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
  SELECT c.status,c.waba_id,c.phone_number_id,c.display_phone_number,c.permission_status,
         c.last_verified_at,c.reauthorization_required_at,c.connected_at,c.disconnected_at,c.token_expires_at
  FROM public.whatsapp_connections c
  WHERE c.profile_id=v_profile_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.whatsapp_owner_disconnect()
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_profile_id uuid := phase2_private.current_auth_uid();
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.whatsapp_connections
  SET status='disconnected',disconnected_at=clock_timestamp(),
      credential_reference=NULL,updated_at=clock_timestamp()
  WHERE profile_id=v_profile_id;
  RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.whatsapp_process_webhook_event(
  p_deduplication_key text,
  p_waba_id text,
  p_phone_number_id text,
  p_provider_message_id text,
  p_event_type text,
  p_status text,
  p_payload_hash text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_existing uuid;
BEGIN
  IF p_deduplication_key IS NULL OR char_length(p_deduplication_key)<16
     OR p_payload_hash IS NULL OR char_length(p_payload_hash)<16 THEN
    RETURN 'INVALID_EVENT';
  END IF;

  SELECT c.profile_id INTO v_profile_id
  FROM public.whatsapp_connections c
  WHERE c.waba_id=p_waba_id AND c.phone_number_id=p_phone_number_id;
  IF v_profile_id IS NULL THEN RETURN 'UNKNOWN_TENANT'; END IF;

  SELECT id INTO v_existing
  FROM public.whatsapp_webhook_events
  WHERE deduplication_key=p_deduplication_key;
  IF v_existing IS NOT NULL THEN RETURN 'DUPLICATE'; END IF;

  INSERT INTO public.whatsapp_webhook_events(
    deduplication_key,waba_id,phone_number_id,provider_message_id,event_type,status,
    payload_hash,tenant_profile_id,processing_status,processed_at
  ) VALUES(
    p_deduplication_key,p_waba_id,p_phone_number_id,p_provider_message_id,p_event_type,p_status,
    p_payload_hash,v_profile_id,'processed',clock_timestamp()
  );

  IF p_provider_message_id IS NOT NULL AND p_status IS NOT NULL THEN
    UPDATE public.notification_jobs
    SET status=CASE p_status WHEN 'sent' THEN 'sent' WHEN 'delivered' THEN 'delivered' WHEN 'read' THEN 'delivered' WHEN 'failed' THEN 'failed' ELSE status END,
        provider_message_id=p_provider_message_id,updated_at=clock_timestamp()
    WHERE provider_message_id=p_provider_message_id;

    UPDATE public.whatsapp_usage
    SET delivery_state=CASE p_status WHEN 'sent' THEN 'sent' WHEN 'delivered' THEN 'delivered' WHEN 'read' THEN 'read' WHEN 'failed' THEN 'failed' ELSE delivery_state END
    WHERE provider_message_id=p_provider_message_id;
  END IF;
  RETURN 'PROCESSED';
END;
$function$;

REVOKE ALL ON FUNCTION public.whatsapp_owner_connection_status(),
  public.whatsapp_owner_disconnect(),public.whatsapp_process_webhook_event(text,text,text,text,text,text,text)
  FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.whatsapp_owner_connection_status(),public.whatsapp_owner_disconnect()
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.whatsapp_process_webhook_event(text,text,text,text,text,text,text)
  TO booking_api;
