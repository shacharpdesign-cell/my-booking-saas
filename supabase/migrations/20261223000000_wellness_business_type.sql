-- Additive fourth single-appointment business category: Wellness.
-- No new booking engine or group-fitness capacity model.

BEGIN;

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_business_type_check;
ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_business_type_check
  CHECK (business_type IN ('barber', 'beauty', 'trainer', 'wellness'));

DO $temporary_postgres_membership$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_auth_members membership
    JOIN pg_catalog.pg_roles granted_role ON granted_role.oid=membership.roleid
    JOIN pg_catalog.pg_roles member_role ON member_role.oid=membership.member
    WHERE granted_role.rolname='booking_executor' AND member_role.rolname='postgres'
  ) THEN
    PERFORM pg_catalog.set_config('phase2.wellness_added_postgres_membership','true',true);
    EXECUTE 'GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres';
  ELSE
    PERFORM pg_catalog.set_config('phase2.wellness_added_postgres_membership','false',true);
  END IF;
END;
$temporary_postgres_membership$;
GRANT CREATE ON SCHEMA public, phase2_private TO booking_executor;
SET ROLE booking_executor;

CREATE OR REPLACE FUNCTION public.public_business_type(p_slug text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE v_type text;
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug)='' THEN RETURN NULL; END IF;
  SELECT p.business_type INTO v_type
  FROM public.profiles p
  WHERE p.slug=pg_catalog.lower(pg_catalog.btrim(p_slug))
  LIMIT 1;
  RETURN v_type;
END;
$function$;

CREATE OR REPLACE FUNCTION phase2_private.guard_business_type_appointment_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=NEW.profile_id
      AND p.business_type IN ('barber','beauty','wellness')
  ) THEN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Appointment booking is not enabled for this business type';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.platform_admin_create_business(
  p_owner_id uuid,
  p_business_name text,
  p_slug text,
  p_business_type text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid;
  v_name text := pg_catalog.btrim(p_business_name);
  v_slug text := pg_catalog.lower(pg_catalog.btrim(p_slug));
  v_existing_name text;
  v_existing_slug text;
  v_existing_type text;
BEGIN
  IF NOT phase2_private.is_platform_admin() THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Platform administrator access required';
  END IF;
  IF p_owner_id IS NULL
     OR v_name IS NULL OR pg_catalog.length(v_name)<2 OR pg_catalog.length(v_name)>120
     OR v_slug IS NULL OR pg_catalog.length(v_slug)>63
     OR v_slug !~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'
     OR p_business_type IS NULL OR p_business_type NOT IN ('barber','beauty','trainer','wellness') THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid business details';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=p_owner_id) THEN
    INSERT INTO public.profiles(id,business_name,slug,weekly_hours,business_type,business_status)
    VALUES(p_owner_id,v_name,v_slug,'{}'::jsonb,p_business_type,'suspended')
    RETURNING id INTO v_profile_id;
  ELSE
    SELECT p.business_name,p.slug,p.business_type
    INTO v_existing_name,v_existing_slug,v_existing_type
    FROM public.profiles p WHERE p.id=p_owner_id;
    IF v_existing_name=v_name AND v_existing_slug=v_slug AND v_existing_type=p_business_type THEN
      RETURN p_owner_id;
    END IF;
    RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='Owner already has a different business profile';
  END IF;
  RETURN v_profile_id;
END;
$function$;

RESET ROLE;
REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;

DO $cleanup_postgres_membership$
BEGIN
  IF pg_catalog.current_setting('phase2.wellness_added_postgres_membership',true)='true' THEN
    EXECUTE 'REVOKE booking_executor FROM postgres GRANTED BY postgres';
  END IF;
END;
$cleanup_postgres_membership$;

COMMENT ON COLUMN public.profiles.business_type IS
  'Business module discriminator: barber, beauty, trainer or wellness.';

COMMIT;
