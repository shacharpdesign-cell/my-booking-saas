-- Additive guided onboarding and transactional customer/appointment migration.

BEGIN;

CREATE TABLE IF NOT EXISTS public.customer_import_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  source_name text NOT NULL,
  row_count integer NOT NULL CHECK(row_count>=0),
  imported_count integer NOT NULL DEFAULT 0,
  duplicate_count integer NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'preview' CHECK(status IN ('preview','committed','failed')),
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  completed_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.customer_import_rows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id uuid NOT NULL REFERENCES public.customer_import_batches(id) ON DELETE CASCADE,
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  row_number integer NOT NULL,
  customer_name text,
  normalized_phone text,
  status text NOT NULL DEFAULT 'preview' CHECK(status IN ('preview','valid','duplicate','invalid','imported','failed')),
  error_code text,
  customer_id uuid REFERENCES public.customers(id) ON DELETE SET NULL,
  UNIQUE(batch_id,row_number)
);

CREATE TABLE IF NOT EXISTS public.appointment_import_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  source_name text NOT NULL,
  row_count integer NOT NULL CHECK(row_count>=0),
  imported_count integer NOT NULL DEFAULT 0,
  conflict_count integer NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'preview' CHECK(status IN ('preview','committed','failed')),
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  completed_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.appointment_import_rows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id uuid NOT NULL REFERENCES public.appointment_import_batches(id) ON DELETE CASCADE,
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  row_number integer NOT NULL,
  customer_name text,
  normalized_phone text,
  service_id uuid,
  start_time timestamptz,
  end_time timestamptz,
  status text NOT NULL DEFAULT 'preview' CHECK(status IN ('preview','valid','conflict','invalid','imported','failed')),
  error_code text,
  appointment_id uuid REFERENCES public.appointments(id) ON DELETE SET NULL,
  UNIQUE(batch_id,row_number)
);

ALTER TABLE public.customer_import_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_import_rows ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointment_import_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointment_import_rows ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS customer_import_owner_batches ON public.customer_import_batches;
CREATE POLICY customer_import_owner_batches ON public.customer_import_batches FOR ALL TO authenticated USING(profile_id=auth.uid()) WITH CHECK(profile_id=auth.uid());
DROP POLICY IF EXISTS customer_import_owner_rows ON public.customer_import_rows;
CREATE POLICY customer_import_owner_rows ON public.customer_import_rows FOR ALL TO authenticated USING(profile_id=auth.uid()) WITH CHECK(profile_id=auth.uid());
DROP POLICY IF EXISTS appointment_import_owner_batches ON public.appointment_import_batches;
CREATE POLICY appointment_import_owner_batches ON public.appointment_import_batches FOR ALL TO authenticated USING(profile_id=auth.uid()) WITH CHECK(profile_id=auth.uid());
DROP POLICY IF EXISTS appointment_import_owner_rows ON public.appointment_import_rows;
CREATE POLICY appointment_import_owner_rows ON public.appointment_import_rows FOR ALL TO authenticated USING(profile_id=auth.uid()) WITH CHECK(profile_id=auth.uid());

REVOKE ALL ON TABLE public.customer_import_batches,public.customer_import_rows,public.appointment_import_batches,public.appointment_import_rows FROM PUBLIC,anon,authenticated,authenticator,booking_api,service_role;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE public.customer_import_batches,public.customer_import_rows,public.appointment_import_batches,public.appointment_import_rows TO authenticated;

CREATE INDEX IF NOT EXISTS customer_import_batch_profile_idx ON public.customer_import_batches(profile_id,created_at DESC);
CREATE INDEX IF NOT EXISTS appointment_import_batch_profile_idx ON public.appointment_import_batches(profile_id,created_at DESC);

CREATE OR REPLACE FUNCTION public.owner_import_customers(p_source_name text,p_rows jsonb)
RETURNS TABLE(batch_id uuid, imported_count integer, duplicate_count integer, invalid_count integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid:=phase2_private.current_auth_uid();
  v_batch_id uuid;
  v_row jsonb;
  v_index integer:=0;
  v_name text;
  v_phone text;
  v_imported integer:=0;
  v_duplicate integer:=0;
  v_invalid integer:=0;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Authentication required'; END IF;
  IF p_source_name IS NULL OR jsonb_typeof(p_rows)<> 'array' THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Invalid customer import'; END IF;
  INSERT INTO public.customer_import_batches(profile_id,source_name,row_count,created_by,status)
  VALUES(v_profile_id,p_source_name,jsonb_array_length(p_rows),v_profile_id,'committed') RETURNING id INTO v_batch_id;

  FOR v_row IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_index:=v_index+1;
    v_name:=btrim(coalesce(v_row->>'name','')); v_phone:=coalesce(v_row->>'phone','');
    BEGIN
      IF v_name='' OR char_length(v_name)>80 OR v_phone!~ '^\+9725[0-9]{8}$' THEN
        v_invalid:=v_invalid+1;
        INSERT INTO public.customer_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,status,error_code)
        VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,'invalid','VALIDATION_ERROR');
      ELSE
        INSERT INTO public.customers(profile_id,name,normalized_phone)
        VALUES(v_profile_id,v_name,v_phone)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN
          v_imported:=v_imported+1;
          INSERT INTO public.customer_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,status,customer_id)
          SELECT v_batch_id,v_profile_id,v_index,v_name,v_phone,'imported',c.id FROM public.customers c WHERE c.profile_id=v_profile_id AND c.normalized_phone=v_phone;
        ELSE
          v_duplicate:=v_duplicate+1;
          INSERT INTO public.customer_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,status,error_code)
          VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,'duplicate','DUPLICATE_PHONE');
        END IF;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      v_invalid:=v_invalid+1;
      INSERT INTO public.customer_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,status,error_code)
      VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,'failed','IMPORT_ERROR');
    END;
  END LOOP;
  UPDATE public.customer_import_batches SET imported_count=v_imported,duplicate_count=v_duplicate,completed_at=clock_timestamp() WHERE id=v_batch_id;
  RETURN QUERY SELECT v_batch_id,v_imported,v_duplicate,v_invalid;
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_import_customers(text,jsonb) FROM PUBLIC,anon,authenticated,booking_api,service_role;
GRANT EXECUTE ON FUNCTION public.owner_import_customers(text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_import_appointments(p_source_name text,p_rows jsonb)
RETURNS TABLE(batch_id uuid, imported_count integer, conflict_count integer, invalid_count integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid:=phase2_private.current_auth_uid();
  v_batch_id uuid;
  v_row jsonb;
  v_index integer:=0;
  v_name text; v_phone text; v_service_id uuid; v_start timestamptz; v_end timestamptz;
  v_customer_id uuid; v_appointment_id uuid; v_price numeric;
  v_imported integer:=0; v_conflict integer:=0; v_invalid integer:=0;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Authentication required'; END IF;
  IF p_source_name IS NULL OR jsonb_typeof(p_rows)<> 'array' THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Invalid appointment import'; END IF;
  INSERT INTO public.appointment_import_batches(profile_id,source_name,row_count,created_by,status)
  VALUES(v_profile_id,p_source_name,jsonb_array_length(p_rows),v_profile_id,'committed') RETURNING id INTO v_batch_id;

  FOR v_row IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_index:=v_index+1;
    v_name:=btrim(coalesce(v_row->>'customerName','')); v_phone:=coalesce(v_row->>'phone','');
    v_service_id:=NULL; v_start:=NULL; v_end:=NULL;
    BEGIN v_service_id:=nullif(v_row->>'serviceId','')::uuid; EXCEPTION WHEN OTHERS THEN v_service_id:=NULL; END;
    BEGIN v_start:=nullif(v_row->>'startTime','')::timestamptz; v_end:=nullif(v_row->>'endTime','')::timestamptz; EXCEPTION WHEN OTHERS THEN v_start:=NULL;v_end:=NULL;END;

    IF v_name='' OR v_phone!~ '^\+9725[0-9]{8}$' OR v_service_id IS NULL OR v_start IS NULL OR v_end IS NULL OR v_end<=v_start THEN
      v_invalid:=v_invalid+1;
      INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,error_code)
      VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'invalid','VALIDATION_ERROR');
    ELSE
      IF EXISTS(SELECT 1 FROM public.appointments a WHERE a.profile_id=v_profile_id AND a.status<> 'cancelled' AND tstzrange(a.start_time,a.end_time,'[)')&&tstzrange(v_start,v_end,'[)')) THEN
        v_conflict:=v_conflict+1;
        INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,error_code)
        VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'conflict','SLOT_CONFLICT');
      ELSE
        SELECT c.id INTO v_customer_id FROM public.customers c WHERE c.profile_id=v_profile_id AND c.normalized_phone=v_phone;
        IF v_customer_id IS NULL THEN
          INSERT INTO public.customers(profile_id,name,normalized_phone) VALUES(v_profile_id,v_name,v_phone) ON CONFLICT DO NOTHING;
          SELECT c.id INTO v_customer_id FROM public.customers c WHERE c.profile_id=v_profile_id AND c.normalized_phone=v_phone;
        END IF;
        IF v_customer_id IS NULL THEN
          v_invalid:=v_invalid+1;
          INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,error_code)
          VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'invalid','CUSTOMER_ERROR');
        ELSE
          SELECT s.price INTO v_price FROM public.services s WHERE s.id=v_service_id AND s.profile_id=v_profile_id AND s.is_active;
          IF NOT FOUND THEN
            v_invalid:=v_invalid+1;
            INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,error_code)
            VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'invalid','SERVICE_ERROR');
          ELSE
            BEGIN
              INSERT INTO public.appointments(id,profile_id,service_id,customer_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
              VALUES(gen_random_uuid(),v_profile_id,v_service_id,v_customer_id,v_name,v_phone,v_start,v_end,'scheduled',GREATEST(1,EXTRACT(EPOCH FROM(v_end-v_start))/60)::integer,v_price)
              RETURNING id INTO v_appointment_id;
              v_imported:=v_imported+1;
              INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,appointment_id)
              VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'imported',v_appointment_id);
            EXCEPTION WHEN exclusion_violation THEN
              v_conflict:=v_conflict+1;
              INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,error_code)
              VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'conflict','SLOT_CONFLICT');
            WHEN OTHERS THEN
              v_invalid:=v_invalid+1;
              INSERT INTO public.appointment_import_rows(batch_id,profile_id,row_number,customer_name,normalized_phone,service_id,start_time,end_time,status,error_code)
              VALUES(v_batch_id,v_profile_id,v_index,v_name,v_phone,v_service_id,v_start,v_end,'failed','IMPORT_ERROR');
            END;
          END IF;
        END IF;
      END IF;
    END IF;
  END LOOP;
  UPDATE public.appointment_import_batches SET imported_count=v_imported,conflict_count=v_conflict,completed_at=clock_timestamp() WHERE id=v_batch_id;
  RETURN QUERY SELECT v_batch_id,v_imported,v_conflict,v_invalid;
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_import_appointments(text,jsonb) FROM PUBLIC,anon,authenticated,booking_api,service_role;
GRANT EXECUTE ON FUNCTION public.owner_import_appointments(text,jsonb) TO authenticated;

COMMIT;
