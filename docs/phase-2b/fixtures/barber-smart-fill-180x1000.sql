-- SYNTHETIC BARBER SMART FILL DATA ONLY. NEVER RUN AGAINST HOSTED OR PRODUCTION.
BEGIN;
SELECT set_config('app.phase2b_fixture_mode','synthetic-only',false);

DO $guard$
BEGIN
  IF current_setting('app.phase2b_fixture_mode', true) IS DISTINCT FROM 'synthetic-only' THEN
    RAISE EXCEPTION 'Barber Smart Fill fixture refused: synthetic-only mode required';
  END IF;
  IF to_regclass('public.barber_smart_fill_rankings') IS NULL THEN
    RAISE EXCEPTION 'Barber Smart Fill fixture refused: ranking migration is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id='a0000000-0000-4000-8000-000000000001' AND business_type='barber') THEN
    RAISE EXCEPTION 'Barber Smart Fill fixture refused: synthetic barber profile missing';
  END IF;
END;
$guard$;

INSERT INTO public.customers (id, profile_id, name, normalized_phone)
SELECT ('d1000000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid,
       'a0000000-0000-4000-8000-000000000001',
       'BARBER SMART FILL ' || lpad(n::text, 3, '0'),
       '+9725800' || lpad(n::text, 5, '0')
FROM generate_series(1,180) n
ON CONFLICT DO NOTHING;

INSERT INTO public.communication_preferences
  (profile_id, customer_id, whatsapp_consent, phone_consent, operational_consent,
   promotional_consent, smart_growth_consent, marketing_opt_out, consent_at)
SELECT 'a0000000-0000-4000-8000-000000000001',
       ('d1000000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid,
       (n%5<>0), (n%5<>0), true, false, (n%5<>0), (n%5=0), clock_timestamp()
FROM generate_series(1,180) n
ON CONFLICT DO NOTHING;

INSERT INTO public.booking_requests
  (id, profile_id, service_id, customer_id, customer_name, customer_phone,
   preferred_dates, communication_preference, consent_at, status,
   management_token_hash, expires_at, offer_consent)
SELECT ('d1b10000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid,
       'a0000000-0000-4000-8000-000000000001',
       ('b0000000-0000-4000-8000-' || lpad(to_hex(1+((n-1)%3)), 12, '0'))::uuid,
       ('d1000000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid,
       'BARBER SMART FILL ' || lpad(n::text,3,'0'),
       '+9725800' || lpad(n::text,5,'0'),
       ARRAY['2026-10-08'::date,'2026-10-09'::date,'2026-10-10'::date],
       'whatsapp', clock_timestamp(), 'open',
       lpad(to_hex(n),64,'0'), clock_timestamp()+interval '30 days', true
FROM generate_series(1,180) n
WHERE n%5<>0
ON CONFLICT DO NOTHING;

DELETE FROM public.appointments
WHERE profile_id='a0000000-0000-4000-8000-000000000001'
  AND (id::text LIKE 'f2b20000-%' OR id::text LIKE 'f2b20001-%');

INSERT INTO public.appointments
  (id, profile_id, service_id, customer_id, customer_name, customer_phone,
   start_time, end_time, status, duration_minutes_snapshot, price_snapshot)
SELECT ('d1a10000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid,
       'a0000000-0000-4000-8000-000000000001',
       ('b0000000-0000-4000-8000-' || lpad(to_hex(1+((n-1)%3)), 12, '0'))::uuid,
       ('d1000000-0000-4000-8000-' || lpad(to_hex(1+((n-1)%180)), 12, '0'))::uuid,
       'BARBER SMART FILL ' || lpad((1+((n-1)%180))::text,3,'0'),
       '+9725800' || lpad((1+((n-1)%180))::text,5,'0'),
       ((('2026-07-01'::date + make_interval(days=>((n-1)*183/1000)::integer))::timestamp
         + make_interval(hours=>8, mins=>(((n-1)%12)*45))) AT TIME ZONE 'Asia/Jerusalem'),
       ((('2026-07-01'::date + make_interval(days=>((n-1)*183/1000)::integer))::timestamp
         + make_interval(hours=>8, mins=>(((n-1)%12)*45))) AT TIME ZONE 'Asia/Jerusalem')
         + make_interval(mins => 45),
       CASE WHEN n%41=0 THEN 'scheduled' WHEN n%19=0 THEN 'no_show' WHEN n%11=0 THEN 'cancelled' ELSE 'completed' END,
       45,
       CASE WHEN n%3=0 THEN 180 ELSE 120 END
FROM generate_series(1,1000) n
ON CONFLICT DO NOTHING;

COMMIT;
