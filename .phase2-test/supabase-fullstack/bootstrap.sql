-- Synthetic public-schema baseline for the isolated local Supabase stack only.
-- Supabase-managed Auth objects, roles, schemas, and policies are never replaced.

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname='booking_executor') THEN
    CREATE ROLE booking_executor NOLOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname='booking_api') THEN
    CREATE ROLE booking_api LOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT;
  END IF;
END
$roles$;

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY,
  business_name text NOT NULL,
  slug text NOT NULL UNIQUE,
  address text,
  city text,
  customer_information text,
  cancellation_notice_hours integer NOT NULL DEFAULT 24,
  weekly_hours jsonb,
  instagram text,
  gallery_urls text[] NOT NULL DEFAULT '{}',
  working_days text[],
  start_hour time,
  end_hour time,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.profiles ADD CONSTRAINT profiles_cancellation_notice_hours_check
  CHECK (cancellation_notice_hours BETWEEN 0 AND 720);

CREATE TABLE public.services (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL,
  name text NOT NULL,
  duration_minutes integer NOT NULL,
  price numeric NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  CONSTRAINT services_profile_id_fkey
    FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE
);

CREATE TABLE public.appointments (
  id uuid PRIMARY KEY,
  profile_id uuid NOT NULL,
  service_id uuid NOT NULL,
  customer_name text NOT NULL,
  customer_phone text,
  start_time timestamptz NOT NULL,
  end_time timestamptz NOT NULL,
  status text DEFAULT 'scheduled',
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT appointments_profile_id_fkey
    FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE,
  CONSTRAINT appointments_service_id_fkey
    FOREIGN KEY (service_id) REFERENCES public.services(id) ON DELETE CASCADE,
  CONSTRAINT unique_appointment_slot UNIQUE (profile_id, start_time)
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointments ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Allow public insert during registration" ON public.profiles
  FOR INSERT WITH CHECK (true);
CREATE POLICY "Profiles are viewable by everyone" ON public.profiles
  FOR SELECT USING (true);
CREATE POLICY "Users can update their own profile" ON public.profiles
  FOR UPDATE USING (auth.uid() = id) WITH CHECK (auth.uid() = id);
CREATE POLICY "Services are viewable by everyone" ON public.services
  FOR SELECT USING (true);
CREATE POLICY "Users can modify their own services" ON public.services
  FOR ALL USING (auth.uid() = profile_id) WITH CHECK (auth.uid() = profile_id);
CREATE POLICY "Anyone can book an appointment" ON public.appointments
  FOR INSERT WITH CHECK (true);
CREATE POLICY "Only business owner can view and manage their appointments" ON public.appointments
  FOR ALL USING (auth.uid() = profile_id) WITH CHECK (auth.uid() = profile_id);

GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT ALL PRIVILEGES ON public.profiles, public.services, public.appointments
  TO anon, authenticated;

CREATE POLICY "phase2b_profiles_executor_select" ON public.profiles
  FOR SELECT TO booking_executor USING (true);
GRANT SELECT ON public.profiles, public.services TO booking_executor;
GRANT SELECT (city, customer_information, cancellation_notice_hours)
  ON public.profiles TO booking_executor;

CREATE FUNCTION public.public_booking_catalog(p_slug text)
RETURNS TABLE(
  business_name text, address text, gallery_urls text[], service_id uuid,
  service_name text, duration_minutes integer, price numeric,
  city text, customer_information text
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog
AS $function$
BEGIN
  IF p_slug IS NULL OR pg_catalog.btrim(p_slug) = '' THEN RETURN; END IF;
  RETURN QUERY
  SELECT p.business_name, p.address, p.gallery_urls,
         s.id, s.name, s.duration_minutes, s.price,
         p.city, p.customer_information
  FROM public.profiles AS p
  JOIN public.services AS s ON s.profile_id = p.id AND s.is_active
  WHERE p.slug = p_slug
  ORDER BY s.name, s.id;
EXCEPTION WHEN OTHERS THEN RETURN;
END;
$function$;
ALTER FUNCTION public.public_booking_catalog(text) OWNER TO booking_executor;
REVOKE ALL ON FUNCTION public.public_booking_catalog(text) FROM PUBLIC, anon, authenticated, booking_api;
GRANT EXECUTE ON FUNCTION public.public_booking_catalog(text) TO anon, authenticated;
