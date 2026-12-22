-- Disposable fullstack assertions for BARBER Smart Fill.
BEGIN;

DO $assert$
BEGIN
  IF (SELECT count(*) FROM public.customers WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND id::text LIKE 'd1000000-%') <> 180 THEN
    RAISE EXCEPTION 'Expected exactly 180 synthetic barber customers';
  END IF;
  IF (SELECT count(*) FROM public.appointments WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND id::text LIKE 'd1a10000-%') <> 1000 THEN
    RAISE EXCEPTION 'Expected exactly 1000 synthetic barber appointments; actual=%',
      (SELECT count(*) FROM public.appointments WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND id::text LIKE 'd1a10000-%');
  END IF;
END;
$assert$;

DO $eligibility$
BEGIN
  RAISE NOTICE 'barber_completed=% barber_consented=% barber_waitlist=%',
    (SELECT count(*) FROM public.appointments WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND status='completed'),
    (SELECT count(*) FROM public.communication_preferences WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND smart_growth_consent=true),
    (SELECT count(*) FROM public.booking_requests WHERE profile_id='a0000000-0000-4000-8000-000000000001' AND status='open' AND offer_consent=true);
END;
$eligibility$;

INSERT INTO public.smart_fill_opportunities
  (id, profile_id, opportunity_type, service_id, opportunity_date, opportunity_start, opportunity_end, explanation)
VALUES
  ('d2000001-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000001','cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-08','17:30','18:00','Synthetic weekday/hour scenario'),
  ('d2000001-0000-4000-8000-000000000002','a0000000-0000-4000-8000-000000000001','cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-09','11:30','12:00','Synthetic Friday/hour scenario'),
  ('d2000001-0000-4000-8000-000000000003','a0000000-0000-4000-8000-000000000001','cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-10','10:30','11:00','Synthetic Saturday/hour scenario'),
  ('d2000001-0000-4000-8000-000000000004','a0000000-0000-4000-8000-000000000001','cancelled_slot','b0000000-0000-4000-8000-000000000002','2026-10-11','13:30','14:00','Synthetic service scenario'),
  ('d2000001-0000-4000-8000-000000000005','a0000000-0000-4000-8000-000000000001','cancelled_slot','b0000000-0000-4000-8000-000000000001','2026-10-12','18:30','19:00','Synthetic Monday/hour scenario');

SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE authenticated;

DO $top$
DECLARE r1 record; r2 record; r3 record; r4 record; r5 record;
BEGIN
  SELECT * INTO r1 FROM public.barber_smart_fill_rank_customers('d2000001-0000-4000-8000-000000000001');
  SELECT * INTO r2 FROM public.barber_smart_fill_rank_customers('d2000001-0000-4000-8000-000000000002');
  SELECT * INTO r3 FROM public.barber_smart_fill_rank_customers('d2000001-0000-4000-8000-000000000003');
  SELECT * INTO r4 FROM public.barber_smart_fill_rank_customers('d2000001-0000-4000-8000-000000000004');
  SELECT * INTO r5 FROM public.barber_smart_fill_rank_customers('d2000001-0000-4000-8000-000000000005');
  IF r1.customer_id IS NULL OR r2.customer_id IS NULL OR r3.customer_id IS NULL OR r4.customer_id IS NULL OR r5.customer_id IS NULL THEN
    RAISE EXCEPTION 'Each synthetic opportunity must return a top candidate';
  END IF;
END;
$top$;

RESET ROLE;
SELECT set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;
DO $cross$
BEGIN
  BEGIN
    PERFORM * FROM public.barber_smart_fill_rank_customers('d2000001-0000-4000-8000-000000000001');
    RAISE EXCEPTION 'Cross-tenant/non-barber ranking unexpectedly succeeded';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%available for barber businesses only%' AND SQLERRM NOT LIKE '%Opportunity not found%' THEN
      RAISE;
    END IF;
  END;
END;
$cross$;
RESET ROLE;

COMMIT;
