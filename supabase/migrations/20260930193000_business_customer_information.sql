-- Add public display information only. Booking rules and existing owner RLS stay unchanged.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

-- Match the existing deployment's temporary role-assignment pattern. No role
-- additional membership persists after this transaction, including on failure/rollback.
DO $preflight$
BEGIN
  IF current_user <> 'postgres' OR pg_has_role('postgres', 'booking_executor', 'SET')
     OR has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR EXISTS (SELECT 1 FROM pg_auth_members WHERE roleid='booking_executor'::regrole
                AND member='postgres'::regrole AND grantor='postgres'::regrole) THEN
    RAISE EXCEPTION 'Expected postgres without executor SET privilege or self-granted membership';
  END IF;
END;
$preflight$;
-- The existing supabase_admin grant (ADMIN true, INHERIT/SET false) is retained.
-- This separate self-grant exists only inside this transaction.
GRANT booking_executor TO postgres WITH INHERIT FALSE, SET TRUE GRANTED BY postgres;
GRANT CREATE ON SCHEMA public TO booking_executor;

ALTER TABLE public.profiles
  ADD COLUMN city text,
  ADD COLUMN customer_information text,
  ADD CONSTRAINT profiles_city_length CHECK (char_length(city) <= 100),
  ADD CONSTRAINT profiles_customer_information_length CHECK (char_length(customer_information) <= 3000),
  ADD CONSTRAINT profiles_address_length CHECK (char_length(address) <= 300);

COMMENT ON COLUMN public.profiles.customer_information IS
  'Owner-authored public plain text; render escaped, preserving line breaks. Does not change booking rules.';

-- Existing auth.uid() = id SELECT/UPDATE policies enforce ownership.
GRANT UPDATE (city, customer_information) ON public.profiles TO authenticated;
GRANT SELECT (city, customer_information) ON public.profiles TO authenticated, booking_executor;

-- PostgreSQL requires recreation to extend a TABLE return type. Keep the existing
-- catalog filtering, function owner, search path and execute grants exactly intact.
DROP FUNCTION public.public_booking_catalog(text);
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
REVOKE CREATE ON SCHEMA public FROM booking_executor;
REVOKE ALL ON FUNCTION public.public_booking_catalog(text) FROM PUBLIC, anon, authenticated, booking_api;
GRANT EXECUTE ON FUNCTION public.public_booking_catalog(text) TO anon, authenticated;
REVOKE booking_executor FROM postgres GRANTED BY postgres;

DO $verify$
BEGIN
  IF pg_has_role('postgres','booking_executor','SET')
     OR has_schema_privilege('booking_executor','public','CREATE') THEN
    RAISE EXCEPTION 'Temporary migration privileges were not removed';
  END IF;
END;
$verify$;

NOTIFY pgrst, 'reload schema';
COMMIT;
