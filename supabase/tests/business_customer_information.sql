BEGIN;
-- Synthetic rows only, inside the migration dry-run transaction. Always rolled back.
INSERT INTO auth.users(id, aud, role) VALUES
 ('7f000000-0000-4000-8000-000000000001','authenticated','authenticated'),
 ('7f000000-0000-4000-8000-000000000002','authenticated','authenticated');
INSERT INTO public.profiles(id,business_name,slug,weekly_hours) VALUES
 ('7f000000-0000-4000-8000-000000000001','Customer info test A','customer-info-transaction-test-a','{}'),
 ('7f000000-0000-4000-8000-000000000002','Customer info test B','customer-info-transaction-test-b','{}');
INSERT INTO public.services(profile_id,name,duration_minutes,price,is_active) VALUES
 ('7f000000-0000-4000-8000-000000000001','Test service',30,100,true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','7f000000-0000-4000-8000-000000000001',true);
DO $test$
DECLARE affected integer;
BEGIN
 UPDATE public.profiles SET address='Test street 1', city='Test city', customer_information=E'Parking\n<script>alert(1)</script>'
 WHERE id='7f000000-0000-4000-8000-000000000001';
 GET DIAGNOSTICS affected=ROW_COUNT;
 IF affected<>1 THEN RAISE EXCEPTION 'Owner update failed'; END IF;
 UPDATE public.profiles SET customer_information='UNAUTHORIZED' WHERE id='7f000000-0000-4000-8000-000000000002';
 GET DIAGNOSTICS affected=ROW_COUNT;
 IF affected<>0 THEN RAISE EXCEPTION 'Cross-owner update was allowed'; END IF;
 BEGIN
   UPDATE public.profiles SET customer_information=repeat('x',3001) WHERE id='7f000000-0000-4000-8000-000000000001';
   RAISE EXCEPTION 'Length limit failed';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 BEGIN
   UPDATE public.profiles SET city=repeat('x',101) WHERE id='7f000000-0000-4000-8000-000000000001';
   RAISE EXCEPTION 'City limit failed';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 BEGIN
   UPDATE public.profiles SET address=repeat('x',301) WHERE id='7f000000-0000-4000-8000-000000000001';
   RAISE EXCEPTION 'Address limit failed';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END;
$test$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $test$
DECLARE row record;
BEGIN
 SELECT * INTO STRICT row FROM public.public_booking_catalog('customer-info-transaction-test-a');
 IF row.city<>'Test city' OR row.address<>'Test street 1' OR row.customer_information<>E'Parking\n<script>alert(1)</script>' THEN
   RAISE EXCEPTION 'Public plain-text catalog/line-break check failed';
 END IF;
 BEGIN
   UPDATE public.profiles SET customer_information='UNAUTHORIZED' WHERE id='7f000000-0000-4000-8000-000000000001';
   RAISE EXCEPTION 'Anonymous update allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END;
$test$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','7f000000-0000-4000-8000-000000000001',true);
UPDATE public.profiles SET customer_information='' WHERE id='7f000000-0000-4000-8000-000000000001';
RESET ROLE;
DO $test$
BEGIN
 IF (SELECT customer_information FROM public.public_booking_catalog('customer-info-transaction-test-a'))<>'' THEN
   RAISE EXCEPTION 'Clearing information failed';
 END IF;
END;
$test$;
ROLLBACK;
SELECT 'PASS: owner-only update, anonymous read, denied foreign/anonymous writes, length limits, plain text, line breaks, clearing; transaction rolled back' AS result;
