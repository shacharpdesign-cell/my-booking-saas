-- Web Push disposable acceptance. Run only in the isolated PostgreSQL container.

CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE authenticator NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE ROLE booking_api NOLOGIN;

CREATE SCHEMA auth;
CREATE SCHEMA phase2_private;

CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql
STABLE
AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;

CREATE OR REPLACE FUNCTION phase2_private.guard_booking_growth_writes()
RETURNS trigger
LANGUAGE plpgsql
AS $$ BEGIN RETURN NEW; END $$;

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY,
  business_type text NOT NULL,
  business_name text
);

CREATE TABLE public.notification_preferences (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE public.notification_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id),
  event_type text NOT NULL,
  event_identity text NOT NULL,
  recipient_kind text NOT NULL,
  recipient_reference text,
  channel text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  deduplication_key text NOT NULL,
  scheduled_at timestamptz NOT NULL,
  status text NOT NULL,
  provider text NOT NULL,
  provider_message_id text,
  attempt_count integer NOT NULL DEFAULT 0,
  next_attempt_at timestamptz,
  claimed_at timestamptz,
  claimed_by text,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(profile_id, deduplication_key)
);

CREATE TABLE public.appointments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id),
  status text NOT NULL,
  start_time timestamptz,
  end_time timestamptz
);

CREATE TABLE public.booking_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id)
);

CREATE TABLE public.trainer_registrations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id),
  session_id uuid NOT NULL,
  status text NOT NULL DEFAULT 'reserved',
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

GRANT USAGE ON SCHEMA public, auth TO authenticated, anon, booking_api;
GRANT SELECT ON public.profiles TO authenticated;

\i /workspace/supabase/migrations/20261227010000_web_push_pwa.sql

DO $$
DECLARE
  owner_a uuid := '11111111-1111-4111-8111-111111111111';
  owner_b uuid := '22222222-2222-4222-8222-222222222222';
  appointment_id uuid;
  waitlist_id uuid;
  registration_id uuid;
  count_before integer;
  count_after integer;
BEGIN
  INSERT INTO public.profiles(id,business_type,business_name)
  VALUES(owner_a,'barber','Owner A'),(owner_b,'beauty','Owner B');

  INSERT INTO public.notification_preferences(profile_id)
  VALUES(owner_a),(owner_b);
  UPDATE public.notification_preferences
  SET web_push_enabled=true,push_new_booking=true,push_cancellation=true,
      push_reschedule=true,push_waitlist=true,push_attendance=true,
      push_fit_registration=true,push_fit_cancellation=true
  WHERE profile_id=owner_a;

  INSERT INTO public.appointments(profile_id,status,start_time,end_time)
  VALUES(owner_a,'scheduled',clock_timestamp()+interval '1 hour',clock_timestamp()+interval '2 hours')
  RETURNING id INTO appointment_id;

  INSERT INTO public.booking_requests(profile_id)
  VALUES(owner_a)
  RETURNING id INTO waitlist_id;

  INSERT INTO public.trainer_registrations(profile_id,session_id,status)
  VALUES(owner_a,gen_random_uuid(),'reserved')
  RETURNING id INTO registration_id;

  IF NOT EXISTS (SELECT 1 FROM public.notification_jobs WHERE profile_id=owner_a AND event_type='appointment_created_push') THEN
    RAISE EXCEPTION 'appointment push job missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notification_jobs WHERE profile_id=owner_a AND event_type='waitlist_request_push') THEN
    RAISE EXCEPTION 'waitlist push job missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notification_jobs WHERE profile_id=owner_a AND event_type='group_fitness_registration_push') THEN
    RAISE EXCEPTION 'fitness push job missing';
  END IF;

  UPDATE public.notification_preferences SET push_new_booking=false WHERE profile_id=owner_a;
  INSERT INTO public.appointments(profile_id,status,start_time,end_time)
  VALUES(owner_a,'scheduled',clock_timestamp()+interval '3 hours',clock_timestamp()+interval '4 hours');

  SELECT count(*) INTO count_before FROM public.notification_jobs
  WHERE profile_id=owner_a AND event_type='appointment_created_push';
  INSERT INTO public.appointments(profile_id,status,start_time,end_time)
  VALUES(owner_a,'scheduled',clock_timestamp()+interval '5 hours',clock_timestamp()+interval '6 hours');
  SELECT count(*) INTO count_after FROM public.notification_jobs
  WHERE profile_id=owner_a AND event_type='appointment_created_push';
  IF count_after <> count_before THEN RAISE EXCEPTION 'event preference was not enforced'; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policies WHERE schemaname='public' AND tablename='owner_push_subscriptions' AND policyname='owner_push_subscriptions_owner') THEN
    RAISE EXCEPTION 'owner push subscription RLS policy missing';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_policies WHERE schemaname='public' AND tablename='push_delivery_attempts' AND policyname='push_delivery_attempts_owner') THEN
    RAISE EXCEPTION 'push delivery attempt RLS policy missing';
  END IF;
END $$;

SET ROLE authenticated;
SET request.jwt.claim.sub = '11111111-1111-4111-8111-111111111111';

INSERT INTO public.owner_push_subscriptions(profile_id,endpoint,p256dh,auth,device_name,status)
VALUES('11111111-1111-4111-8111-111111111111','https://push.example.com/device-a','p256dh-a','auth-a','Phone','active')
ON CONFLICT(profile_id,endpoint) DO UPDATE SET status='active';

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.owner_push_subscriptions
    WHERE profile_id='22222222-2222-4222-8222-222222222222'
  ) THEN
    RAISE EXCEPTION 'cross-tenant push subscription unexpectedly visible';
  END IF;
END $$;

RESET ROLE;

SELECT 'WEB_PUSH_LOCAL_MIGRATION_PASS' AS result;
