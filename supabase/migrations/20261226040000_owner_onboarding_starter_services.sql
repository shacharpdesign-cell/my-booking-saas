-- Authenticated-owner onboarding provisioning with inactive starter drafts.
-- Additive only; do not apply hosted until approved.

CREATE OR REPLACE FUNCTION public.complete_owner_onboarding(
  p_business_name text,
  p_slug text,
  p_business_type text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_owner_id uuid := phase2_private.current_auth_uid();
  v_name text := btrim(coalesce(p_business_name,''));
  v_slug text := lower(btrim(coalesce(p_slug,'')));
BEGIN
  IF v_owner_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;
  IF char_length(v_name) < 2 OR char_length(v_name)>120 THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid business name'; END IF;
  IF v_slug !~ '^[a-z0-9]+(?:-[a-z0-9]+)*$' OR char_length(v_slug)>63 THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid business slug'; END IF;
  IF p_business_type NOT IN ('barber','beauty','wellness','trainer') THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid business type'; END IF;

  INSERT INTO public.profiles(id,business_name,slug,business_type,business_status)
  VALUES(v_owner_id,v_name,v_slug,p_business_type,'active')
  ON CONFLICT(id) DO UPDATE SET
    business_name=EXCLUDED.business_name,
    slug=EXCLUDED.slug,
    business_type=EXCLUDED.business_type;

  IF p_business_type='trainer' THEN
    INSERT INTO public.services(profile_id,name,description,duration_minutes,price,default_capacity,is_active)
    SELECT v_owner_id,name,description,duration_minutes,price,default_capacity,false
    FROM (VALUES
      ('Power Reformer','שיעור כוח קבוצתי',50,180,8),
      ('Strength 45','אימון כוח קצר',45,140,8)
    ) AS starter(name,description,duration_minutes,price,default_capacity)
    WHERE NOT EXISTS (SELECT 1 FROM public.services s WHERE s.profile_id=v_owner_id AND s.name=starter.name);
  ELSIF p_business_type='beauty' THEN
    INSERT INTO public.services(profile_id,name,duration_minutes,price,is_active)
    SELECT v_owner_id,name,duration_minutes,price,false
    FROM (VALUES
      ('ניקוי עמוק לפנים',60,360),
      ('ייעוץ עור אישי',30,180)
    ) AS starter(name,duration_minutes,price)
    WHERE NOT EXISTS (SELECT 1 FROM public.services s WHERE s.profile_id=v_owner_id AND s.name=starter.name);
  ELSIF p_business_type='wellness' THEN
    INSERT INTO public.services(profile_id,name,duration_minutes,price,is_active)
    SELECT v_owner_id,name,duration_minutes,price,false
    FROM (VALUES
      ('דיקור סיני',60,280),
      ('ייעוץ נטורופתיה',45,300)
    ) AS starter(name,duration_minutes,price)
    WHERE NOT EXISTS (SELECT 1 FROM public.services s WHERE s.profile_id=v_owner_id AND s.name=starter.name);
  ELSE
    INSERT INTO public.services(profile_id,name,duration_minutes,price,is_active)
    SELECT v_owner_id,name,duration_minutes,price,false
    FROM (VALUES
      ('תספורת ועיצוב',45,180),
      ('פן ועיצוב שיער',45,220)
    ) AS starter(name,duration_minutes,price)
    WHERE NOT EXISTS (SELECT 1 FROM public.services s WHERE s.profile_id=v_owner_id AND s.name=starter.name);
  END IF;

  RETURN true;
END;
$function$;

REVOKE ALL ON FUNCTION public.complete_owner_onboarding(text,text,text)
  FROM PUBLIC, anon, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.complete_owner_onboarding(text,text,text) TO authenticated;
