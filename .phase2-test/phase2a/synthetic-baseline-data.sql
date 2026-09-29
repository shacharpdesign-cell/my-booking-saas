-- Synthetic Phase 2A evidence only. No customer records from any real database.
-- The two appointment identities/statuses/times are test values for the
-- transformed migration copy. The third profile is a disposable orphan guard.

INSERT INTO auth.users (id) VALUES
  ('a2000000-0000-4000-8000-000000000001'),
  ('a2000000-0000-4000-8000-000000000002'),
  ('a0000000-0000-4000-8000-000000000001'),
  ('a0000000-0000-4000-8000-000000000002');

INSERT INTO public.profiles
  (id, business_name, slug, address, weekly_hours, instagram, gallery_urls)
VALUES
  ('a2000000-0000-4000-8000-000000000001', 'SYNTHETIC PHASE 2A A', 'p2a-a', 'TEST ADDRESS',
   '{"4":{"is_open":true,"start":"08:00","end":"20:00"}}', NULL, '{}'),
  ('a2000000-0000-4000-8000-000000000002', 'SYNTHETIC PHASE 2A B', 'p2a-b', 'TEST ADDRESS',
   '{"4":{"is_open":true,"start":"09:05","end":"18:05"}}', NULL, '{}'),
  ('a2000000-0000-4000-8000-000000000003', 'SYNTHETIC ORPHAN GUARD', 'p2a-orphan', 'TEST ADDRESS',
   '{}', NULL, '{}');

INSERT INTO public.services (id, profile_id, name, duration_minutes, price)
VALUES
  ('b2000000-0000-4000-8000-000000000001',
   'a2000000-0000-4000-8000-000000000001', 'SYNTHETIC SERVICE A', 30, 100),
  ('b2000000-0000-4000-8000-000000000002',
   'a2000000-0000-4000-8000-000000000002', 'SYNTHETIC SERVICE B', 20, 80);

INSERT INTO public.appointments
  (id, profile_id, service_id, customer_name, customer_phone,
   start_time, end_time, status)
VALUES
  ('f2a10000-0000-4000-8000-000000000001',
   'a2000000-0000-4000-8000-000000000001',
   'b2000000-0000-4000-8000-000000000001',
   'SYNTHETIC P2A CUSTOMER A', '+999555000001',
   TIMESTAMPTZ '2026-09-30 09:00:00+00', TIMESTAMPTZ '2026-09-30 09:30:00+00', 'noshow'),
  ('f2a10000-0000-4000-8000-000000000002',
   'a2000000-0000-4000-8000-000000000001',
   'b2000000-0000-4000-8000-000000000001',
   'SYNTHETIC P2A CUSTOMER B', '+999555000002',
   TIMESTAMPTZ '2026-09-30 09:30:00+00', TIMESTAMPTZ '2026-09-30 10:00:00+00', 'scheduled');