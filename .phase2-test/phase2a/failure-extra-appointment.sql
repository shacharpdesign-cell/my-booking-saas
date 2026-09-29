-- Negative fixture: an unrelated appointment must fail the exact-evidence gate.
INSERT INTO public.appointments
  (id, profile_id, service_id, customer_name, customer_phone,
   start_time, end_time, status)
VALUES
  ('f2a10000-0000-4000-8000-000000000099',
   'a2000000-0000-4000-8000-000000000001',
   'b2000000-0000-4000-8000-000000000001',
   'SYNTHETIC UNBOUND CUSTOMER', '+999555000099',
   TIMESTAMPTZ '2026-10-02 09:00:00+00', TIMESTAMPTZ '2026-10-02 09:30:00+00', 'scheduled');