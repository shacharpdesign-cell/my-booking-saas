-- Additive local/next-phase branding support. Not applied to hosted databases.
ALTER TABLE public.appearance_settings
  ADD COLUMN IF NOT EXISTS logo_url text,
  ADD COLUMN IF NOT EXISTS cover_url text;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS instagram_url text,
  ADD COLUMN IF NOT EXISTS facebook_url text,
  ADD COLUMN IF NOT EXISTS gallery_urls text[] NOT NULL DEFAULT '{}'::text[],
  ADD COLUMN IF NOT EXISTS phone text;

GRANT SELECT,UPDATE ON TABLE public.profiles TO authenticated;
GRANT UPDATE (instagram_url,facebook_url,business_name,address,city,customer_information,business_description,google_review_url,accent_color,logo_url,cover_url,weekly_hours,cancellation_notice_hours,phone) ON public.profiles TO authenticated;

ALTER TABLE public.onboarding_progress
  ADD COLUMN IF NOT EXISTS branding_done boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS preview_done boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS sharing_done boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS wizard_draft jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS wizard_step integer NOT NULL DEFAULT 1 CHECK (wizard_step BETWEEN 1 AND 4);

CREATE TABLE IF NOT EXISTS public.business_image_assets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('logo','cover','gallery')),
  storage_path text NOT NULL UNIQUE,
  public_url text NOT NULL,
  mime_type text NOT NULL DEFAULT 'image/webp',
  byte_size integer NOT NULL CHECK (byte_size > 0),
  width integer NOT NULL CHECK (width > 0),
  height integer NOT NULL CHECK (height > 0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE public.business_image_assets ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS business_image_assets_owner ON public.business_image_assets;
CREATE POLICY business_image_assets_owner ON public.business_image_assets
  FOR ALL TO authenticated
  USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());

DROP POLICY IF EXISTS business_branding_owner_all ON storage.objects;
DROP POLICY IF EXISTS business_branding_owner_insert ON storage.objects;
DROP POLICY IF EXISTS business_branding_owner_update ON storage.objects;
DROP POLICY IF EXISTS business_branding_owner_delete ON storage.objects;

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES ('business-branding','business-branding',true,400000,ARRAY['image/webp']::text[])
ON CONFLICT (id) DO UPDATE SET
  public=EXCLUDED.public,
  file_size_limit=EXCLUDED.file_size_limit,
  allowed_mime_types=EXCLUDED.allowed_mime_types;

CREATE OR REPLACE FUNCTION public.public_branding_catalog(p_slug text)
RETURNS TABLE(template_id text,accent_color text,logo_url text,cover_url text,gallery text[],description text,instagram_url text,facebook_url text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
BEGIN
  RETURN QUERY
  SELECT CASE
           WHEN coalesce(a.template_id,p.business_type)='barber' THEN 'terra'
           WHEN coalesce(a.template_id,p.business_type)='beauty' THEN 'luxury'
           ELSE coalesce(a.template_id,CASE p.business_type WHEN 'beauty' THEN 'luxury' ELSE 'terra' END)
         END,
         coalesce(a.accent_color,p.accent_color),
         coalesce(p.logo_url,a.logo_url),coalesce(p.cover_url,a.cover_url),
         CASE WHEN a.gallery IS NOT NULL AND jsonb_typeof(a.gallery)='array'
              THEN ARRAY(SELECT jsonb_array_elements_text(a.gallery))
              ELSE p.gallery_urls END,
         coalesce(a.description,p.business_description),p.instagram_url,p.facebook_url
  FROM public.profiles p
  LEFT JOIN public.appearance_settings a ON a.profile_id=p.id
  WHERE p.slug=p_slug AND p.business_status='active';
END;
$function$;
REVOKE ALL ON FUNCTION public.public_branding_catalog(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.public_branding_catalog(text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.branding_asset_reserve(
  p_profile_id uuid,
  p_kind text,
  p_byte_size integer,
  p_replace_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_count integer;
  v_total bigint;
  v_replacing_size integer := 0;
BEGIN
  IF auth.uid() IS NOT NULL AND p_profile_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Cross-tenant branding asset access denied'; END IF;
  IF p_kind NOT IN ('logo','cover','gallery') THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid image kind'; END IF;
  IF p_byte_size <= 0 THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Invalid image size'; END IF;
  PERFORM pg_advisory_xact_lock(hashtext(p_profile_id::text));
  SELECT count(*),coalesce(sum(byte_size),0) INTO v_count,v_total
  FROM public.business_image_assets WHERE profile_id=p_profile_id;
  IF p_replace_id IS NOT NULL THEN
    SELECT byte_size INTO v_replacing_size FROM public.business_image_assets
    WHERE id=p_replace_id AND profile_id=p_profile_id;
  END IF;
  IF p_kind='logo' AND EXISTS(SELECT 1 FROM public.business_image_assets WHERE profile_id=p_profile_id AND kind='logo' AND id IS DISTINCT FROM p_replace_id) THEN
    RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='One logo is allowed';
  END IF;
  IF p_kind='cover' AND EXISTS(SELECT 1 FROM public.business_image_assets WHERE profile_id=p_profile_id AND kind='cover' AND id IS DISTINCT FROM p_replace_id) THEN
    RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='One cover is allowed';
  END IF;
  IF p_kind='gallery' AND p_replace_id IS NULL AND v_count>=8 THEN
    RAISE EXCEPTION USING ERRCODE='54000', MESSAGE='Eight images maximum';
  END IF;
  IF v_total-v_replacing_size+p_byte_size>2500000 THEN
    RAISE EXCEPTION USING ERRCODE='54000', MESSAGE='2.5 MB storage quota exceeded';
  END IF;
  IF p_kind='logo' AND p_byte_size>150000 THEN RAISE EXCEPTION USING ERRCODE='54000', MESSAGE='Logo limit exceeded'; END IF;
  IF p_kind='cover' AND p_byte_size>400000 THEN RAISE EXCEPTION USING ERRCODE='54000', MESSAGE='Cover limit exceeded'; END IF;
  IF p_kind='gallery' AND p_byte_size>250000 THEN RAISE EXCEPTION USING ERRCODE='54000', MESSAGE='Gallery image limit exceeded'; END IF;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.branding_asset_reserve(uuid,text,integer,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.branding_asset_reserve(uuid,text,integer,uuid) TO authenticated,service_role;
