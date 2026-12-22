-- Additive local/sandbox billing release candidate. Not approved for hosted execution.
-- Provider-neutral platform subscription and reconciliation extension.

ALTER TABLE public.subscription_plans
  ADD COLUMN IF NOT EXISTS trial_period_days integer NOT NULL DEFAULT 0 CHECK (trial_period_days >= 0),
  ADD COLUMN IF NOT EXISTS billing_cycle text NOT NULL DEFAULT 'monthly' CHECK (billing_cycle IN ('monthly')),
  ADD COLUMN IF NOT EXISTS provider_plan_ref text;

ALTER TABLE public.business_subscriptions
  ADD COLUMN IF NOT EXISTS monthly_amount_minor integer NOT NULL DEFAULT 0 CHECK (monthly_amount_minor >= 0),
  ADD COLUMN IF NOT EXISTS currency text NOT NULL DEFAULT 'ILS' CHECK (currency IN ('ILS')),
  ADD COLUMN IF NOT EXISTS billing_cycle text NOT NULL DEFAULT 'monthly' CHECK (billing_cycle IN ('monthly')),
  ADD COLUMN IF NOT EXISTS next_payment_date date,
  ADD COLUMN IF NOT EXISTS trial_ends_at timestamptz,
  ADD COLUMN IF NOT EXISTS provider_customer_ref text,
  ADD COLUMN IF NOT EXISTS provider_subscription_ref text,
  ADD COLUMN IF NOT EXISTS last_verified_at timestamptz;

ALTER TABLE public.payment_transactions
  ADD COLUMN IF NOT EXISTS billing_period text,
  ADD COLUMN IF NOT EXISTS source text NOT NULL DEFAULT 'provider' CHECK (source IN ('provider','manual','system')),
  ADD COLUMN IF NOT EXISTS provider_event_id text,
  ADD COLUMN IF NOT EXISTS accounting_document_id text,
  ADD COLUMN IF NOT EXISTS is_verified boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS failure_reason text,
  ADD COLUMN IF NOT EXISTS corrected_by uuid REFERENCES auth.users(id);

CREATE TABLE IF NOT EXISTS public.billing_payment_attempts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  payment_transaction_id uuid REFERENCES public.payment_transactions(id) ON DELETE SET NULL,
  billing_period text,
  amount_minor integer NOT NULL CHECK (amount_minor >= 0),
  currency text NOT NULL DEFAULT 'ILS' CHECK (currency IN ('ILS')),
  status text NOT NULL CHECK (status IN ('pending','verified','failed','cancelled','ambiguous','refunded')),
  provider text NOT NULL DEFAULT 'morning',
  provider_attempt_ref text,
  provider_event_ref text,
  failure_code text,
  failure_detail_sanitized text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (provider, provider_attempt_ref)
);

CREATE TABLE IF NOT EXISTS public.billing_accounting_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  payment_transaction_id uuid REFERENCES public.payment_transactions(id) ON DELETE SET NULL,
  provider text NOT NULL DEFAULT 'morning',
  provider_document_ref text NOT NULL,
  document_number text,
  document_type text,
  amount_minor integer NOT NULL CHECK (amount_minor >= 0),
  currency text NOT NULL DEFAULT 'ILS' CHECK (currency IN ('ILS')),
  viewing_url text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (provider, provider_document_ref)
);

CREATE TABLE IF NOT EXISTS public.billing_provider_customers (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'morning',
  provider_customer_ref text NOT NULL,
  provider_subscription_ref text,
  environment text NOT NULL CHECK (environment IN ('sandbox','production')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (provider, environment, provider_customer_ref)
);

CREATE TABLE IF NOT EXISTS public.billing_webhook_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider text NOT NULL DEFAULT 'morning',
  provider_delivery_id text,
  provider_event_id text,
  topic text NOT NULL,
  environment text NOT NULL CHECK (environment IN ('sandbox','production')),
  signature_verified boolean NOT NULL DEFAULT false,
  processing_status text NOT NULL DEFAULT 'received' CHECK (processing_status IN ('received','verified','ignored','rejected','failed')),
  payload_hash text NOT NULL,
  received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  processed_at timestamptz,
  UNIQUE (provider, provider_delivery_id)
);

CREATE TABLE IF NOT EXISTS public.billing_manual_corrections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  payment_transaction_id uuid REFERENCES public.payment_transactions(id) ON DELETE SET NULL,
  billing_period text NOT NULL,
  amount_minor integer NOT NULL CHECK (amount_minor >= 0),
  currency text NOT NULL DEFAULT 'ILS' CHECK (currency IN ('ILS')),
  note text NOT NULL CHECK (char_length(note) BETWEEN 3 AND 1000),
  actor_id uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE public.billing_payment_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_accounting_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_provider_customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_webhook_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_manual_corrections ENABLE ROW LEVEL SECURITY;

CREATE POLICY owner_billing_attempts ON public.billing_payment_attempts FOR SELECT TO authenticated USING (profile_id = auth.uid());
CREATE POLICY owner_billing_documents ON public.billing_accounting_documents FOR SELECT TO authenticated USING (profile_id = auth.uid());
CREATE POLICY owner_billing_provider_customer ON public.billing_provider_customers FOR SELECT TO authenticated USING (profile_id = auth.uid());
CREATE POLICY owner_billing_manual_corrections ON public.billing_manual_corrections FOR SELECT TO authenticated USING (profile_id = auth.uid());

CREATE OR REPLACE FUNCTION public.platform_admin_billing_overview()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  result jsonb;
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Platform administrator access required';
  END IF;
  SELECT jsonb_build_object(
    'totalBusinesses',(SELECT count(*) FROM public.profiles),
    'activeSubscriptions',(SELECT count(*) FROM public.business_subscriptions WHERE status='active'),
    'trialSubscriptions',(SELECT count(*) FROM public.business_subscriptions WHERE status='trial'),
    'payingBusinesses',(SELECT count(DISTINCT profile_id) FROM public.payment_transactions WHERE is_verified=true),
    'awaitingPayment',(SELECT count(*) FROM public.business_subscriptions WHERE status IN ('past_due','suspended','disabled')),
    'failedPayments',(SELECT count(*) FROM public.billing_payment_attempts WHERE status='failed'),
    'expectedMonthlyRecurringRevenueMinor',(SELECT coalesce(sum(monthly_amount_minor),0) FROM public.business_subscriptions WHERE status IN ('trial','active','past_due')),
    'verifiedReceivedRevenueMinor',(SELECT coalesce(sum(amount_minor),0) FROM public.payment_transactions WHERE is_verified=true),
    'outstandingBalancesMinor',(SELECT coalesce(sum(monthly_amount_minor),0) FROM public.business_subscriptions WHERE status IN ('past_due','disabled'))
  ) INTO result;
  RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.platform_admin_billing_businesses(p_search text DEFAULT '', p_limit integer DEFAULT 200, p_offset integer DEFAULT 0)
RETURNS TABLE(
  id uuid,
  business_name text,
  slug text,
  business_type text,
  business_status text,
  subscription_status text,
  plan_id text,
  monthly_amount_minor integer,
  next_payment_date date,
  trial_ends_at timestamptz,
  provider_customer_ref text,
  provider_subscription_ref text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Platform administrator access required';
  END IF;
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 OR p_offset IS NULL OR p_offset < 0 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid billing pagination';
  END IF;
  RETURN QUERY
  SELECT p.id,p.business_name,p.slug,p.business_type,p.business_status,
         coalesce(bs.status,'disabled'),bs.plan_id,coalesce(bs.monthly_amount_minor,0),bs.next_payment_date,bs.trial_ends_at,
         bs.provider_customer_ref,bs.provider_subscription_ref
  FROM public.profiles p
  LEFT JOIN public.business_subscriptions bs ON bs.profile_id=p.id
  WHERE p_search IS NULL OR p_search='' OR p.business_name ILIKE '%'||p_search||'%' OR p.slug ILIKE '%'||p_search||'%'
  ORDER BY p.created_at DESC,p.id
  LIMIT p_limit OFFSET p_offset;
END;
$function$;

CREATE OR REPLACE FUNCTION public.platform_admin_record_manual_payment(
  p_profile_id uuid,
  p_amount_minor integer,
  p_currency text,
  p_billing_period text,
  p_note text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_payment_id uuid;
  v_correction_id uuid;
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Platform administrator access required';
  END IF;
  IF p_profile_id IS NULL OR p_amount_minor IS NULL OR p_amount_minor < 0 OR p_currency IS NULL OR p_currency!='ILS'
     OR p_billing_period !~ '^\d{4}-\d{2}$' OR p_note IS NULL OR char_length(p_note) NOT BETWEEN 3 AND 1000 THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid manual payment correction';
  END IF;
  INSERT INTO public.payment_transactions(profile_id,kind,status,amount_minor,currency,provider,provider_transaction_id,billing_period,source,is_verified,corrected_by)
  VALUES(p_profile_id,'subscription','captured',p_amount_minor,p_currency,'manual','manual-'||gen_random_uuid(),p_billing_period,'manual',true,v_actor)
  RETURNING id INTO v_payment_id;
  INSERT INTO public.billing_manual_corrections(profile_id,payment_transaction_id,billing_period,amount_minor,currency,note,actor_id)
  VALUES(p_profile_id,v_payment_id,p_billing_period,p_amount_minor,p_currency,p_note,v_actor)
  RETURNING id INTO v_correction_id;
  UPDATE public.business_subscriptions
  SET status='active',last_verified_at=clock_timestamp(),updated_at=clock_timestamp()
  WHERE profile_id=p_profile_id;
  RETURN v_correction_id;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.platform_admin_billing_overview() TO authenticated;
GRANT EXECUTE ON FUNCTION public.platform_admin_billing_businesses(text, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.platform_admin_record_manual_payment(uuid, integer, text, text, text) TO authenticated;
