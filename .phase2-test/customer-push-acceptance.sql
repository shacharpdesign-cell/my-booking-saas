-- Customer Web Push disposable migration acceptance.

DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='authenticator') THEN CREATE ROLE authenticator NOLOGIN; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF; END $$;
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='booking_api') THEN CREATE ROLE booking_api NOLOGIN; END IF; END $$;
CREATE SCHEMA auth;
CREATE SCHEMA phase2_private;

CREATE OR REPLACE FUNCTION phase2_private.guard_booking_growth_writes()
RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$;

CREATE TABLE public.profiles(id uuid PRIMARY KEY,business_type text,slug text);
CREATE TABLE public.services(id uuid PRIMARY KEY,profile_id uuid,UNIQUE(profile_id,id));
CREATE TABLE public.appointments(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),profile_id uuid REFERENCES public.profiles(id),service_id uuid,status text,start_time timestamptz,end_time timestamptz,customer_id uuid);
CREATE TABLE public.booking_requests(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),profile_id uuid REFERENCES public.profiles(id),management_token_hash text,offer_consent boolean,status text);
CREATE TABLE public.attendance_confirmations(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),profile_id uuid REFERENCES public.profiles(id),appointment_id uuid REFERENCES public.appointments(id),status text,requested_at timestamptz DEFAULT clock_timestamp());
CREATE TABLE public.availability_offers(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),profile_id uuid REFERENCES public.profiles(id),waitlist_request_id uuid REFERENCES public.booking_requests(id),status text);
CREATE TABLE public.notification_jobs(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),profile_id uuid NOT NULL, event_type text,event_identity text,recipient_kind text,recipient_reference text,channel text,payload jsonb NOT NULL DEFAULT '{}'::jsonb,deduplication_key text,scheduled_at timestamptz,status text,provider text,provider_message_id text,attempt_count integer DEFAULT 0,next_attempt_at timestamptz,claimed_at timestamptz,claimed_by text,last_error text,created_at timestamptz DEFAULT clock_timestamp(),updated_at timestamptz DEFAULT clock_timestamp(),UNIQUE(profile_id,deduplication_key));
CREATE TABLE phase2_private.appointment_cancellation_tokens(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),appointment_id uuid REFERENCES public.appointments(id),token_hash text,expires_at timestamptz);

\i /workspace/supabase/migrations/20261228000000_customer_web_push.sql

DO $$
DECLARE owner_a uuid:='11111111-1111-4111-8111-111111111111'; owner_b uuid:='22222222-2222-4222-8222-222222222222'; appointment_a uuid; appointment_b uuid; token_a text:='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; token_b text:='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'; subscription_a uuid;
BEGIN
  INSERT INTO public.profiles(id,business_type,slug) VALUES(owner_a,'barber','owner-a'),(owner_b,'beauty','owner-b');
  INSERT INTO public.appointments(id,profile_id,status,start_time,end_time) VALUES(gen_random_uuid(),owner_a,'scheduled',clock_timestamp()+interval '48 hours',clock_timestamp()+interval '49 hours') RETURNING id INTO appointment_a;
  INSERT INTO phase2_private.appointment_cancellation_tokens(appointment_id,token_hash,expires_at) VALUES(appointment_a,token_a,clock_timestamp()+interval '30 days');
  SELECT public.customer_push_subscription_upsert(token_a,'https://push.example.com/device-a','p256dh-test','auth-test','Phone') INTO subscription_a;
  IF subscription_a IS NULL THEN RAISE EXCEPTION 'customer subscription missing'; END IF;
  INSERT INTO public.appointments(id,profile_id,status,start_time,end_time) VALUES(gen_random_uuid(),owner_b,'scheduled',clock_timestamp()+interval '48 hours',clock_timestamp()+interval '49 hours') RETURNING id INTO appointment_b;
  INSERT INTO phase2_private.appointment_cancellation_tokens(appointment_id,token_hash,expires_at) VALUES(appointment_b,token_b,clock_timestamp()+interval '30 days');
  BEGIN
    PERFORM public.customer_push_subscription_upsert(token_b,'https://push.example.com/device-b','p256dh-test','auth-test','Tablet');
  EXCEPTION WHEN OTHERS THEN RAISE; END;
  IF NOT EXISTS(SELECT 1 FROM public.customer_push_subscriptions WHERE profile_id=owner_a AND appointment_id=appointment_a) THEN RAISE EXCEPTION 'tenant subscription missing'; END IF;
  IF EXISTS(SELECT 1 FROM public.customer_push_subscriptions WHERE profile_id=owner_b AND appointment_id=appointment_a) THEN RAISE EXCEPTION 'cross-tenant subscription'; END IF;
  IF NOT public.customer_push_subscription_revoke(token_a,'https://push.example.com/device-a') THEN RAISE EXCEPTION 'subscription revoke missing'; END IF;
END $$;

SELECT 'CUSTOMER_PUSH_LOCAL_MIGRATION_PASS' AS result;
