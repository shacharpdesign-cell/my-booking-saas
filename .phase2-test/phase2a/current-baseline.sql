-- CURRENT BASELINE ONLY. Synthetic schema matching the Phase 2A audited shape.
-- Deliberately does not contain Phase 2A/2B columns, functions or constraints.
-- No production rows, identifiers, credentials, or migrations are included.

CREATE SCHEMA auth;
CREATE SCHEMA extensions;

CREATE TABLE auth.users (
  id uuid PRIMARY KEY,
  aud text,
  role text
);

CREATE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql STABLE
SET search_path = pg_catalog
AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY,
  business_name text NOT NULL,
  slug text NOT NULL UNIQUE,
  address text,
  city text,
  customer_information text,
  weekly_hours jsonb,
  instagram text,
  gallery_urls text[] NOT NULL DEFAULT '{}',
  working_days text[],
  start_hour time,
  end_hour time,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.services (
  id uuid PRIMARY KEY,
  profile_id uuid NOT NULL,
  name text NOT NULL,
  duration_minutes integer NOT NULL,
  price numeric NOT NULL,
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
GRANT USAGE ON SCHEMA auth TO anon, authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated;
GRANT ALL PRIVILEGES ON public.profiles, public.services, public.appointments
  TO anon, authenticated;
