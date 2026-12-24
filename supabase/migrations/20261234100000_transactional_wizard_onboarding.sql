-- Local/release artifact: transactional wizard provisioning for BARBER and BEAUTY.
-- Preserves existing profiles and uses stable onboarding service keys.

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS onboarding_key text;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS phone text;

ALTER TABLE public.onboarding_progress
  ADD COLUMN IF NOT EXISTS wizard_draft jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS wizard_step integer NOT NULL DEFAULT 1 CHECK (wizard_step BETWEEN 1 AND 4);

CREATE UNIQUE INDEX IF NOT EXISTS profiles_slug_unique_idx ON public.profiles(slug)
  WHERE slug IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS services_profile_onboarding_key_unique_idx ON public.services(profile_id,onboarding_key)
  WHERE onboarding_key IS NOT NULL;

CREATE OR REPLACE FUNCTION public.complete_owner_onboarding_wizard(
  p_business_name text,
  p_slug text,
  p_business_type text,
  p_draft jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_owner_id uuid := phase2_private.current_auth_uid();
  v_name text := btrim(coalesce(p_business_name,''));
  v_slug text := lower(btrim(coalesce(p_slug,'')));
  v_type text := p_business_type;
  v_duplicate uuid;
  v_service jsonb;
  v_key text;
  v_service_name text;
  v_duration integer;
  v_price numeric;
  v_service_id uuid;
  v_template text;
  v_start text;
  v_end text;
  v_weekly jsonb;
  v_day integer;
  v_verified boolean;
  v_existing_profile boolean := false;
  v_already_completed boolean := false;
BEGIN
  IF v_owner_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF char_length(v_name) < 2 OR char_length(v_name)>120 THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid business name'; END IF;
  IF v_slug !~ '^[a-z0-9]+(?:-[a-z0-9]+)*$' OR char_length(v_slug)>63 THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid business slug'; END IF;
  IF v_type NOT IN ('barber','beauty') THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Wizard supports BARBER and BEAUTY only'; END IF;

  SELECT id INTO v_duplicate FROM public.profiles WHERE slug=v_slug AND id IS DISTINCT FROM v_owner_id LIMIT 1;
  IF v_duplicate IS NOT NULL THEN RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='Public booking slug already exists'; END IF;

  SELECT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_owner_id) INTO v_existing_profile;
  SELECT EXISTS(SELECT 1 FROM public.onboarding_progress WHERE profile_id=v_owner_id AND completed_at IS NOT NULL) INTO v_already_completed;

  IF NOT v_existing_profile THEN
    INSERT INTO public.profiles(id,business_name,slug,business_type,business_status,phone,address,weekly_hours)
    VALUES(v_owner_id,v_name,v_slug,v_type,'active',
           left(btrim(coalesce(p_draft->>'phone','')),30),
           left(btrim(coalesce(p_draft->>'address','')),300),
           '{}'::jsonb);
  END IF;

  IF v_already_completed THEN
    SELECT EXISTS(
      SELECT 1 FROM public.profiles p
      WHERE p.id=v_owner_id
        AND p.business_status='active'
    ) INTO v_verified;
    IF NOT v_verified THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='Wizard provisioning verification failed'; END IF;
    RETURN jsonb_build_object('completed',true,'already_completed',true,'profile_id',v_owner_id,'slug',coalesce((SELECT slug FROM public.profiles WHERE id=v_owner_id),v_slug),'verified',true);
  END IF;

  v_start:=coalesce(p_draft->>'startTime','09:00');
  v_end:=coalesce(p_draft->>'endTime','18:00');
  v_weekly:='{}'::jsonb;
  FOR v_day IN 0..6 LOOP
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p_draft->'workingDays','[]'::jsonb)) d WHERE btrim(d::text,'"')::integer=v_day) THEN
      v_weekly:=v_weekly||jsonb_build_object(v_day::text,
        jsonb_build_object('is_open',true,'start',v_start,'end',v_end,
          'intervals',jsonb_build_array(jsonb_build_object('start',v_start,'end',v_end))));
    ELSE
      v_weekly:=v_weekly||jsonb_build_object(v_day::text,
        jsonb_build_object('is_open',false,'start',v_start,'end',v_end,
          'intervals','[]'::jsonb));
    END IF;
  END LOOP;
  UPDATE public.profiles SET weekly_hours=v_weekly WHERE id=v_owner_id;

  IF p_draft->'services' IS NULL OR jsonb_typeof(p_draft->'services')<> 'array' THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid services draft';
  END IF;

  FOR v_service IN SELECT value FROM jsonb_array_elements(p_draft->'services') LOOP
    v_key:=lower(left(btrim(coalesce(v_service->>'key','service')),64));
    v_service_name:=btrim(coalesce(v_service->>'name',''));
    v_duration:=NULLIF(v_service->>'duration','')::integer;
    v_price:=NULLIF(v_service->>'price','')::numeric;
    IF v_key='' OR char_length(v_service_name)<1 OR char_length(v_service_name)>120 OR v_duration IS NULL OR v_duration<=0 OR v_duration>480 OR v_price IS NULL OR v_price<0 THEN
      RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid service draft';
    END IF;

    SELECT id INTO v_service_id FROM public.services
      WHERE profile_id=v_owner_id AND onboarding_key=v_key LIMIT 1;
    IF v_service_id IS NULL THEN
      SELECT id INTO v_service_id FROM public.services
        WHERE profile_id=v_owner_id AND name=v_service_name LIMIT 1;
    END IF;
    IF v_service_id IS NULL THEN
      INSERT INTO public.services(profile_id,name,duration_minutes,price,is_active,onboarding_key)
      VALUES(v_owner_id,v_service_name,v_duration,v_price,true,v_key)
      RETURNING id INTO v_service_id;
    ELSE
      UPDATE public.services SET name=v_service_name,duration_minutes=v_duration,price=v_price,is_active=true,onboarding_key=v_key
      WHERE id=v_service_id AND profile_id=v_owner_id;
    END IF;
  END LOOP;

  UPDATE public.services SET is_active=false
  WHERE profile_id=v_owner_id AND onboarding_key IS NULL;

  INSERT INTO public.booking_policies(profile_id,lead_time_minutes,advance_booking_days,buffer_minutes,reschedule_notice_hours)
  VALUES(v_owner_id,0,90,0,24)
  ON CONFLICT(profile_id) DO NOTHING;

  v_template:=lower(left(btrim(coalesce(p_draft->>'templateId','')),30));
  IF v_type='barber' AND v_template NOT IN ('terra','noir','lavender') THEN v_template:='terra'; END IF;
  IF v_type='beauty' AND v_template NOT IN ('luxury','soft','natural') THEN v_template:='luxury'; END IF;
  INSERT INTO public.appearance_settings(profile_id,draft_template_id,template_id,accent_color,published_at)
  VALUES(v_owner_id,v_template,v_template,NULL,clock_timestamp())
  ON CONFLICT(profile_id) DO NOTHING;

  INSERT INTO public.onboarding_progress(profile_id,business_type_done,business_info_done,services_done,hours_done,cancellation_done,appearance_done,branding_done,preview_done,sharing_done,wizard_draft,wizard_step,completed_at)
  VALUES(v_owner_id,true,true,true,true,true,true,false,true,true,p_draft,4,clock_timestamp())
  ON CONFLICT(profile_id) DO UPDATE SET business_type_done=true,business_info_done=true,services_done=true,hours_done=true,
    cancellation_done=true,appearance_done=true,branding_done=false,preview_done=true,sharing_done=true,
    wizard_draft=EXCLUDED.wizard_draft,wizard_step=4,completed_at=clock_timestamp();

  SELECT EXISTS(
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_owner_id AND p.slug=v_slug AND p.business_name=v_name AND p.business_type=v_type
      AND p.address IS NOT DISTINCT FROM NULLIF(btrim(coalesce(p_draft->>'address','')), '')
      AND p.phone IS NOT DISTINCT FROM NULLIF(btrim(coalesce(p_draft->>'phone','')), '')
  ) AND EXISTS(
    SELECT 1 FROM public.appearance_settings a WHERE a.profile_id=v_owner_id AND a.template_id=v_template
  ) AND EXISTS(
    SELECT 1 FROM public.booking_policies b WHERE b.profile_id=v_owner_id
  ) AND EXISTS(
    SELECT 1 FROM public.onboarding_progress o WHERE o.profile_id=v_owner_id AND o.completed_at IS NOT NULL
  ) INTO v_verified;

  IF NOT v_verified THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='Wizard provisioning verification failed'; END IF;

  RETURN jsonb_build_object('completed',true,'already_completed',false,'profile_id',v_owner_id,'slug',v_slug,'verified',true);
END;
$function$;

REVOKE ALL ON FUNCTION public.complete_owner_onboarding_wizard(text,text,text,jsonb) FROM PUBLIC,anon,service_role,booking_api;
GRANT EXECUTE ON FUNCTION public.complete_owner_onboarding_wizard(text,text,text,jsonb) TO authenticated;
