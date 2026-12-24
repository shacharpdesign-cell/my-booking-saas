CREATE OR REPLACE FUNCTION public.public_available_slots_safe(p_slug text,p_service_id uuid,p_local_date date)
RETURNS TABLE(start_at timestamptz,local_label text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE v_profile_id uuid; v_slot record; v_lead integer := 0; v_buffer integer := 0; v_duration integer := 0;
BEGIN
  SELECT id INTO v_profile_id FROM public.profiles WHERE slug=p_slug AND business_status='active';
  IF NOT FOUND THEN RETURN; END IF;
  SELECT coalesce(lead_time_minutes,0),coalesce(buffer_minutes,0) INTO v_lead,v_buffer FROM public.booking_policies WHERE profile_id=v_profile_id;
  SELECT coalesce(duration_minutes,0) INTO v_duration FROM public.services WHERE id=p_service_id AND profile_id=v_profile_id;
  FOR v_slot IN SELECT s.start_at,s.local_label FROM public.public_available_slots(p_slug,p_service_id,p_local_date) s LOOP
    IF v_slot.start_at >= clock_timestamp()+make_interval(mins=>coalesce(v_lead,0))
       AND NOT EXISTS (
         SELECT 1 FROM public.appointments a
         WHERE a.profile_id=v_profile_id AND a.status <> 'cancelled'
           AND tstzrange(a.start_time-make_interval(mins=>coalesce(v_buffer,0)),a.end_time+make_interval(mins=>coalesce(v_buffer,0)),'[)')
               && tstzrange(v_slot.start_at,v_slot.start_at+make_interval(mins=>coalesce(v_duration,0)),'[)')
       )
       AND NOT EXISTS (
         SELECT 1 FROM public.personal_slot_locks l
         WHERE l.profile_id=v_profile_id AND l.active=true
           AND tstzrange(l.start_at,l.end_at,'[)') && tstzrange(v_slot.start_at,v_slot.start_at+make_interval(mins=>coalesce(v_duration,0)),'[)')
       ) THEN
      RETURN QUERY SELECT v_slot.start_at,v_slot.local_label;
    END IF;
  END LOOP;
END;
$function$;
