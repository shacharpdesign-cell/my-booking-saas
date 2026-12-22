-- Expose separate availability-offer consent in the owner waitlist contract.
-- Additive only; do not apply to Hosted databases without approval.

DROP FUNCTION IF EXISTS public.owner_waitlist_list(text,integer);

CREATE OR REPLACE FUNCTION public.owner_waitlist_list(p_status text DEFAULT NULL,p_limit integer DEFAULT 50)
RETURNS TABLE(
  request_id uuid, customer_name text, preferred_dates date[], preferred_start time, preferred_end time,
  communication_preference text, status text, offered_at timestamptz, expires_at timestamptz,
  service_id uuid, session_id uuid, industry_type text, offer_consent boolean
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
         r.communication_preference,r.status,r.offered_at,r.expires_at,r.service_id,r.session_id,r.industry_type,
         r.offer_consent
  FROM public.booking_requests r
  WHERE r.profile_id=v_profile_id
    AND (p_status IS NULL OR p_status='' OR r.status=p_status)
  ORDER BY r.created_at DESC
  LIMIT GREATEST(1,LEAST(COALESCE(p_limit,50),200));
END;
$function$;

REVOKE ALL ON FUNCTION public.owner_waitlist_list(text,integer)
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.owner_waitlist_list(text,integer) TO authenticated;
