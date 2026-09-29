-- SYNTHETIC TEST DATA ONLY. DO NOT RUN AGAINST PRODUCTION.
-- Executed only by the isolated harness in a disposable Phase 2B database.
-- Never point a production connection at this file or remove its safety checks.
--
-- Preconditions:
--   1. A separately reviewed isolated Phase 2A/2B test schema is installed.
--   2. It includes duration_minutes_snapshot, services.is_active,
--      profiles.slot_interval_minutes, appointments.price_snapshot, and the
--      half-open appointments_no_overlap exclusion constraint.
--   3. A local test harness created the two synthetic Auth users documented in
--      README.md. This seed does not create or inspect Auth contact metadata.
--   4. In this disposable session only, explicitly run:
--      SET app.phase2b_fixture_mode = 'synthetic-only';
--
-- The Phase 2A proposal in docs/phase-2a is bound to production-specific
-- remediation evidence and exactly two appointments. Do not use it as this
-- fixture's bootstrap and do not substitute this dataset into that proposal.

BEGIN;

DO $fixture_guard$
BEGIN
  IF current_setting('app.phase2b_fixture_mode', true) IS DISTINCT FROM 'synthetic-only' THEN
    RAISE EXCEPTION 'Fixture seed refused: explicitly mark a disposable session synthetic-only';
  END IF;

  IF (SELECT count(*) FROM auth.users
      WHERE id IN ('a0000000-0000-4000-8000-000000000001'::uuid,
                   'a0000000-0000-4000-8000-000000000002'::uuid,
                   'a0000000-0000-4000-8000-000000000003'::uuid)) <> 3 THEN
    RAISE EXCEPTION 'Fixture seed refused: synthetic admin and both owner Auth IDs must be provisioned';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id IN ('a0000000-0000-4000-8000-000000000001'::uuid,
                 'a0000000-0000-4000-8000-000000000002'::uuid)
       OR slug IN ('fixture-business-a', 'fixture-business-b')
  ) OR EXISTS (
    SELECT 1 FROM public.services
    WHERE id::text LIKE 'b0000000-0000-4000-8000-%'
  ) OR EXISTS (
    SELECT 1 FROM public.customers
    WHERE id::text LIKE 'c0000000-0000-4000-8000-%'
  ) OR EXISTS (
    SELECT 1 FROM public.appointments
    WHERE id::text LIKE 'f2b20000-%' OR id::text LIKE 'f2b20001-%'
  ) THEN
    RAISE EXCEPTION 'Fixture seed refused: one or more deterministic fixture IDs already exist';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'public.appointments'::regclass
      AND t.tgname = 'phase2a_appointment_write_barrier'
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Fixture seed refused: prepare fixture data in an isolated test harness; do not bypass the Phase 2A write barrier';
  END IF;
END;
$fixture_guard$;

CREATE TEMP TABLE phase2b_fixture_businesses (
  business_key text PRIMARY KEY,
  owner_id uuid NOT NULL UNIQUE,
  business_name text NOT NULL,
  slug text NOT NULL UNIQUE,
  business_category text NOT NULL CHECK (business_category IN ('barber','nail_technician')),
  address text NOT NULL,
  slot_interval_minutes integer NOT NULL,
  weekly_hours jsonb NOT NULL
) ON COMMIT DROP;

INSERT INTO phase2b_fixture_businesses VALUES
  ('A', 'a0000000-0000-4000-8000-000000000001',
   'SYNTHETIC BUSINESS A', 'fixture-business-a', 'barber', 'TEST ADDRESS A', 15,
   '{
     "0":{"is_open":true,"start":"08:00","end":"20:00"},
     "1":{"is_open":true,"start":"08:00","end":"20:00"},
     "2":{"is_open":true,"start":"08:00","end":"20:00"},
     "3":{"is_open":true,"start":"08:00","end":"20:00"},
     "4":{"is_open":true,"start":"08:00","end":"20:00"},
     "5":{"is_open":true,"start":"08:00","end":"13:00"},
     "6":{"is_open":true,"start":"08:00","end":"13:00"}
   }'::jsonb),
  ('B', 'a0000000-0000-4000-8000-000000000002',
   'SYNTHETIC BUSINESS B', 'fixture-business-b', 'nail_technician', 'TEST ADDRESS B', 20,
   '{
     "0":{"is_open":true,"start":"09:05","end":"13:05"},
     "1":{"is_open":true,"start":"10:15","end":"16:15"},
     "2":{"is_open":true,"start":"09:05","end":"15:05"},
     "3":{"is_open":true,"start":"09:05","end":"12:05"},
     "4":{"is_open":true,"start":"11:05","end":"18:05"},
     "5":{"is_open":true,"start":"09:05","end":"13:05"},
     "6":{"is_open":false}
   }'::jsonb);

CREATE TEMP TABLE phase2b_fixture_services (
  service_key text PRIMARY KEY,
  business_key text NOT NULL,
  service_id uuid NOT NULL UNIQUE,
  service_name text NOT NULL,
  duration_minutes integer NOT NULL,
  price numeric NOT NULL,
  is_active boolean NOT NULL
) ON COMMIT DROP;

INSERT INTO phase2b_fixture_services VALUES
  ('A_HAIR_30', 'A', 'b0000000-0000-4000-8000-000000000001', 'TEST HAIRCUT A', 30, 120, true),
  ('A_BEARD_20', 'A', 'b0000000-0000-4000-8000-000000000002', 'TEST BEARD A', 20, 80, true),
  ('A_STYLE_45', 'A', 'b0000000-0000-4000-8000-000000000003', 'TEST STYLE A', 45, 180, true),
  ('A_INACTIVE_30', 'A', 'b0000000-0000-4000-8000-000000000004', 'TEST INACTIVE A', 30, 999, false),
  ('B_BEARD_20', 'B', 'b0000000-0000-4000-8000-000000000011', 'TEST BEARD B', 20, 70, true),
  ('B_HAIR_30', 'B', 'b0000000-0000-4000-8000-000000000012', 'TEST HAIRCUT B', 30, 100, true),
  ('B_STYLE_45', 'B', 'b0000000-0000-4000-8000-000000000013', 'TEST STYLE B', 45, 150, true);

INSERT INTO public.profiles (id, business_name, slug, address, weekly_hours, slot_interval_minutes)
SELECT owner_id, business_name, slug, address, weekly_hours, slot_interval_minutes
FROM phase2b_fixture_businesses;

INSERT INTO public.services (id, profile_id, name, duration_minutes, price, is_active)
SELECT s.service_id, b.owner_id, s.service_name, s.duration_minutes, s.price, s.is_active
FROM phase2b_fixture_services s
JOIN phase2b_fixture_businesses b USING (business_key);

CREATE TEMP TABLE phase2b_fixture_customers (
  customer_key text PRIMARY KEY,
  business_key text NOT NULL,
  customer_id uuid NOT NULL UNIQUE,
  customer_name text NOT NULL,
  customer_phone text NOT NULL,
  UNIQUE (business_key, customer_phone)
) ON COMMIT DROP;

INSERT INTO phase2b_fixture_customers
SELECT 'A' || lpad(n::text, 2, '0'), 'A',
       ('c0000000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid,
       'SYNTHETIC CUSTOMER A' || lpad(n::text, 2, '0'),
       '+972500000' || lpad(n::text, 3, '0')
FROM generate_series(1, 20) AS g(n)
UNION ALL
SELECT 'B' || lpad(n::text, 2, '0'), 'B',
       ('c0000000-0000-4000-8000-' || lpad(to_hex(20 + n), 12, '0'))::uuid,
       'SYNTHETIC CUSTOMER B' || lpad(n::text, 2, '0'),
       CASE WHEN n = 1 THEN '+972500000001'
            ELSE '+972500000' || lpad((20 + n)::text, 3, '0') END
FROM generate_series(1, 4) AS g(n);

INSERT INTO public.customers (id, profile_id, name, normalized_phone)
SELECT customer_id, b.owner_id, c.customer_name, c.customer_phone
FROM phase2b_fixture_customers c
JOIN phase2b_fixture_businesses b USING (business_key);

CREATE TEMP TABLE phase2b_fixture_patterns (
  customer_key text NOT NULL,
  service_key text NOT NULL,
  anchor_date date NOT NULL,
  step_days integer NOT NULL,
  visit_count integer NOT NULL,
  local_start time NOT NULL,
  status text NOT NULL
) ON COMMIT DROP;

-- All dates/times are explicit local fixture labels. Intervals are calculated
-- as elapsed minutes after resolving each label through Asia/Jerusalem rules.
INSERT INTO phase2b_fixture_patterns VALUES
  ('A01','A_HAIR_30','2026-09-03',21,8,'17:30','completed'),
  ('A02','A_HAIR_30','2026-09-03',28,6,'09:00','completed'),
  ('A03','A_HAIR_30','2026-08-14',0,1,'09:45','completed'),
  ('A04','A_BEARD_20','2026-09-03',28,3,'13:00','completed'),
  ('A05','A_HAIR_30','2026-09-03',21,5,'11:30','completed'),
  ('A06','A_BEARD_20','2026-09-20',14,5,'14:00','completed'),
  ('A07','A_HAIR_30','2026-09-23',14,6,'18:00','completed'),
  ('A08','A_STYLE_45','2026-09-18',28,5,'09:00','completed'),
  ('A09','A_HAIR_30','2026-09-21',21,5,'17:00','completed'),
  ('A10','A_BEARD_20','2026-09-24',14,6,'15:00','completed'),
  ('A12','A_STYLE_45','2026-09-23',21,4,'10:00','completed'),
  ('A13','A_STYLE_45','2026-09-16',28,3,'14:00','completed'),
  ('A14','A_HAIR_30','2026-08-01',60,4,'12:00','completed'),
  ('A15','A_BEARD_20','2026-09-20',180,3,'08:00','completed'),
  ('A16','A_HAIR_30','2026-09-25',0,1,'10:00','completed'),
  ('A17','A_BEARD_20','2026-09-25',30,3,'11:00','completed'),
  ('A18','A_HAIR_30','2026-08-20',21,4,'10:30','completed'),
  ('A19','A_STYLE_45','2026-09-24',28,3,'19:00','completed'),
  ('A20','A_HAIR_30','2026-10-01',56,3,'17:30','cancelled'),
  ('B01','B_BEARD_20','2026-09-21',21,5,'09:05','completed'),
  ('B02','B_HAIR_30','2026-09-23',28,5,'10:05','completed'),
  ('B03','B_STYLE_45','2026-09-25',14,5,'11:05','completed'),
  ('B04','B_BEARD_20','2026-09-27',30,5,'12:45','completed');

WITH generated AS (
  SELECT p.customer_key, p.service_key,
         p.anchor_date - (g.visit_no * p.step_days) AS local_date,
         p.local_start, p.status
  FROM phase2b_fixture_patterns p
  CROSS JOIN LATERAL generate_series(0, p.visit_count - 1) AS g(visit_no)
), extra_history AS (
  -- CUSTOMER_E has one no-show. It is not counted as a completed visit.
  SELECT 'A05'::text AS customer_key, 'A_HAIR_30'::text AS service_key,
         DATE '2026-09-24' AS local_date, TIME '11:30' AS local_start,
         'no_show'::text AS status
  UNION ALL
  -- CUSTOMER_A11 deliberately has irregular dates, weekdays, and time ranges.
  SELECT v.customer_key, 'A_HAIR_30', v.local_date, v.local_start, 'completed'
  FROM (VALUES
    ('A11'::text, DATE '2026-05-01', TIME '12:00'),
    ('A11'::text, DATE '2026-06-15', TIME '13:00'),
    ('A11'::text, DATE '2026-08-02', TIME '10:00'),
    ('A11'::text, DATE '2026-09-24', TIME '09:00')
  ) AS v(customer_key, local_date, local_start)
), all_history AS (
  SELECT * FROM generated
  UNION ALL
  SELECT * FROM extra_history
), resolved AS (
  SELECT h.customer_key, h.service_key, h.status,
         (h.local_date + h.local_start) AT TIME ZONE 'Asia/Jerusalem' AS start_at,
         c.customer_id, c.customer_name, c.customer_phone, b.owner_id AS profile_id,
         s.service_id, s.duration_minutes, s.price
  FROM all_history h
  JOIN phase2b_fixture_customers c USING (customer_key)
  JOIN phase2b_fixture_businesses b USING (business_key)
  JOIN phase2b_fixture_services s USING (service_key, business_key)
), numbered AS (
  SELECT row_number() OVER (
           ORDER BY customer_key, start_at, status, service_key
         ) AS fixture_no,
         *
  FROM resolved
)
INSERT INTO public.appointments
  (id, profile_id, service_id, customer_id, customer_name, customer_phone,
   start_time, end_time, status, duration_minutes_snapshot, price_snapshot)
SELECT ('f2b20000-0000-4000-8000-' || lpad(to_hex(fixture_no), 12, '0'))::uuid,
       profile_id, service_id, customer_id, customer_name, customer_phone,
       start_at, start_at + make_interval(mins => duration_minutes), status,
       duration_minutes, price
FROM numbered;

-- Seven explicit engine fixtures: occupied, cancelled, back-to-back, same
-- instant in separate businesses, and exact closing-time fit.
WITH scenario_rows AS (
  SELECT * FROM (VALUES
    ('f2b20001-0000-4000-8000-000000000001'::uuid,'A','A_STYLE_45','A03',DATE '2026-10-08',TIME '09:30','scheduled'),
    ('f2b20001-0000-4000-8000-000000000002'::uuid,'A','A_HAIR_30','A20',DATE '2026-10-08',TIME '11:00','cancelled'),
    ('f2b20001-0000-4000-8000-000000000003'::uuid,'A','A_HAIR_30','A03',DATE '2026-10-08',TIME '12:00','scheduled'),
    ('f2b20001-0000-4000-8000-000000000004'::uuid,'A','A_BEARD_20','A04',DATE '2026-10-08',TIME '12:30','scheduled'),
    ('f2b20001-0000-4000-8000-000000000005'::uuid,'A','A_BEARD_20','A06',DATE '2026-10-08',TIME '13:45','scheduled'),
    ('f2b20001-0000-4000-8000-000000000006'::uuid,'B','B_BEARD_20','B04',DATE '2026-10-08',TIME '13:45','scheduled'),
    ('f2b20001-0000-4000-8000-000000000007'::uuid,'A','A_STYLE_45','A08',DATE '2026-10-09',TIME '12:15','scheduled')
  ) AS v(appointment_id, business_key, service_key, customer_key, local_date, local_start, status)
), resolved AS (
  SELECT r.*, c.customer_id, b.owner_id AS profile_id, s.service_id, s.duration_minutes, s.price,
         c.customer_name, c.customer_phone,
         (r.local_date + r.local_start) AT TIME ZONE 'Asia/Jerusalem' AS start_at
  FROM scenario_rows r
  JOIN phase2b_fixture_businesses b USING (business_key)
  JOIN phase2b_fixture_services s USING (service_key, business_key)
  JOIN phase2b_fixture_customers c USING (customer_key)
)
INSERT INTO public.appointments
  (id, profile_id, service_id, customer_id, customer_name, customer_phone,
   start_time, end_time, status, duration_minutes_snapshot, price_snapshot)
SELECT appointment_id, profile_id, service_id, customer_id, customer_name, customer_phone,
       start_at, start_at + make_interval(mins => duration_minutes), status,
       duration_minutes, price
FROM resolved;

DO $fixture_assertions$
BEGIN
  IF (SELECT count(*) FROM public.profiles
      WHERE id IN ('a0000000-0000-4000-8000-000000000001'::uuid,
                   'a0000000-0000-4000-8000-000000000002'::uuid)) <> 2 THEN
    RAISE EXCEPTION 'Fixture assertion failed: expected exactly two synthetic businesses';
  END IF;
  IF (SELECT count(*) FROM public.services
      WHERE id::text LIKE 'b0000000-0000-4000-8000-%') <> 7 THEN
    RAISE EXCEPTION 'Fixture assertion failed: expected exactly seven synthetic services';
  END IF;
  IF (SELECT count(*) FROM public.appointments
      WHERE id::text LIKE 'f2b20000-0000-4000-8000-%') <> 103 THEN
    RAISE EXCEPTION 'Fixture assertion failed: expected exactly 103 synthetic historical appointments';
  END IF;
  IF (SELECT count(*) FROM public.appointments
      WHERE id::text LIKE 'f2b20001-0000-4000-8000-%') <> 7 THEN
    RAISE EXCEPTION 'Fixture assertion failed: expected exactly seven engine scenario appointments';
  END IF;
  IF (SELECT count(DISTINCT normalized_phone) FROM public.customers
      WHERE id::text LIKE 'c0000000-0000-4000-8000-%') <> 23 THEN
    RAISE EXCEPTION 'Fixture assertion failed: expected 23 normalized phones across 24 business-scoped customers';
  END IF;
  IF (SELECT count(*) FROM public.customers
      WHERE id::text LIKE 'c0000000-0000-4000-8000-%') <> 24 THEN
    RAISE EXCEPTION 'Fixture assertion failed: expected exactly 24 business-scoped synthetic customers';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.customers a JOIN public.customers b
      ON a.normalized_phone=b.normalized_phone AND a.profile_id<>b.profile_id AND a.id<>b.id
    WHERE a.id='c0000000-0000-4000-8000-000000000001'
      AND b.id='c0000000-0000-4000-8000-000000000015'
      AND a.normalized_phone='+972500000001'
  ) THEN
    RAISE EXCEPTION 'Fixture assertion failed: same-phone cross-business isolation fixture is missing';
  END IF;
  IF EXISTS (
    SELECT profile_id, normalized_phone FROM public.customers
    GROUP BY profile_id, normalized_phone HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Fixture assertion failed: duplicate customer key within a business';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.appointments a
    JOIN public.customers c ON c.id=a.customer_id
    WHERE c.profile_id<>a.profile_id
  ) THEN
    RAISE EXCEPTION 'Fixture assertion failed: appointment/customer business mismatch';
  END IF;
END;
$fixture_assertions$;

COMMIT;