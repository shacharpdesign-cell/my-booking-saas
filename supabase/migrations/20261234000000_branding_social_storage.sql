-- Additive local/next-phase branding support. Not applied to hosted databases.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS instagram_url text,
  ADD COLUMN IF NOT EXISTS facebook_url text,
  ADD COLUMN IF NOT EXISTS gallery_urls text[] NOT NULL DEFAULT '{}'::text[];

ALTER TABLE public.onboarding_progress
  ADD COLUMN IF NOT EXISTS branding_done boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS preview_done boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS sharing_done boolean NOT NULL DEFAULT false;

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
