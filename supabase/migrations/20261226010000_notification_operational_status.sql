-- Additive notification operational status for owner review parity.
-- Prepared locally only; do not apply without separate approval.

ALTER TABLE public.notification_center_items
  ADD COLUMN IF NOT EXISTS priority text NOT NULL DEFAULT 'normal'
    CHECK (priority IN ('low','normal','medium','high')),
  ADD COLUMN IF NOT EXISTS operational_status text NOT NULL DEFAULT 'open'
    CHECK (operational_status IN ('open','snoozed','dismissed','resolved','expired')),
  ADD COLUMN IF NOT EXISTS resolved_at timestamptz,
  ADD COLUMN IF NOT EXISTS resolution_type text,
  ADD COLUMN IF NOT EXISTS resolved_by uuid;

CREATE INDEX IF NOT EXISTS notification_center_owner_operational_created_idx
  ON public.notification_center_items(profile_id, operational_status, created_at DESC);
CREATE INDEX IF NOT EXISTS notification_center_owner_priority_created_idx
  ON public.notification_center_items(profile_id, priority, created_at DESC);

CREATE OR REPLACE FUNCTION public.notification_owner_list_advanced(
  p_event_type text DEFAULT NULL,
  p_operational_status text DEFAULT NULL,
  p_is_read boolean DEFAULT NULL,
  p_priority text DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_from timestamptz DEFAULT NULL,
  p_through timestamptz DEFAULT NULL,
  p_limit integer DEFAULT 100
)
RETURNS TABLE(
  id uuid,
  event_type text,
  event_identity text,
  payload jsonb,
  link_type text,
  link_reference text,
  is_read boolean,
  operational_status text,
  priority text,
  created_at timestamptz,
  resolved_at timestamptz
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
  SELECT n.id,n.event_type,n.event_identity,n.payload,n.link_type,n.link_reference,n.is_read,
         n.operational_status,n.priority,n.created_at,n.resolved_at
  FROM public.notification_center_items n
  WHERE n.profile_id=v_profile_id
    AND n.recipient_kind='owner'
    AND (p_event_type IS NULL OR p_event_type='' OR n.event_type=p_event_type)
    AND (p_operational_status IS NULL OR p_operational_status='' OR n.operational_status=p_operational_status)
    AND (p_is_read IS NULL OR n.is_read=p_is_read)
    AND (p_priority IS NULL OR p_priority='' OR n.priority=p_priority)
    AND (p_from IS NULL OR n.created_at>=p_from)
    AND (p_through IS NULL OR n.created_at<=p_through)
    AND (p_search IS NULL OR p_search='' OR
         COALESCE(n.payload::text,'') ILIKE '%'||replace(replace(p_search,'%','\\%'),'_','\\_')||'%')
  ORDER BY
    CASE WHEN n.operational_status='open' THEN 0 ELSE 1 END,
    CASE n.priority WHEN 'high' THEN 0 WHEN 'medium' THEN 1 WHEN 'normal' THEN 2 ELSE 3 END,
    n.created_at DESC
  LIMIT GREATEST(1,LEAST(COALESCE(p_limit,50),200));
END;
$function$;

CREATE OR REPLACE FUNCTION public.notification_owner_resolve(
  p_notification_id uuid,
  p_resolution_type text DEFAULT 'completed'
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_type text := CASE WHEN p_resolution_type IN ('completed','dismissed','snoozed','expired') THEN p_resolution_type ELSE 'completed' END;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  UPDATE public.notification_center_items
  SET operational_status=CASE WHEN v_type='dismissed' THEN 'dismissed' WHEN v_type='snoozed' THEN 'snoozed' WHEN v_type='expired' THEN 'expired' ELSE 'resolved' END,
      resolved_at=CASE WHEN v_type='snoozed' THEN resolved_at ELSE pg_catalog.clock_timestamp() END,
      resolution_type=v_type,
      resolved_by=v_profile_id,
      is_read=true,
      read_at=COALESCE(read_at,pg_catalog.clock_timestamp())
  WHERE id=p_notification_id AND profile_id=v_profile_id AND recipient_kind='owner';
  RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.notification_owner_list_advanced(text,text,boolean,text,text,timestamptz,timestamptz,integer)
  FROM PUBLIC, anon, booking_api, service_role;
REVOKE ALL ON FUNCTION public.notification_owner_resolve(uuid,text)
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.notification_owner_list_advanced(text,text,boolean,text,text,timestamptz,timestamptz,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.notification_owner_resolve(uuid,text) TO authenticated;
