BEGIN;
INSERT INTO auth.users(id,aud,role) VALUES ('7f000000-0000-4000-8000-000000000003','authenticated','authenticated');
INSERT INTO public.profiles(id,business_name,slug,weekly_hours,cancellation_notice_hours)
VALUES ('7f000000-0000-4000-8000-000000000003','Policy test','policy-transaction-test','{}',24);
INSERT INTO public.services(profile_id,name,duration_minutes,price,is_active)
VALUES ('7f000000-0000-4000-8000-000000000003','Test service',30,100,true);
SET LOCAL ROLE anon;
DO $test$
BEGIN
 IF (SELECT cancellation_notice_hours FROM public.public_booking_catalog('policy-transaction-test')) IS DISTINCT FROM 24 THEN RAISE EXCEPTION 'Policy not available anonymously'; END IF;
END;
$test$;
RESET ROLE;
UPDATE public.profiles SET cancellation_notice_hours=0 WHERE id='7f000000-0000-4000-8000-000000000003';
SET LOCAL ROLE anon;
DO $test$
BEGIN
 IF (SELECT cancellation_notice_hours FROM public.public_booking_catalog('policy-transaction-test')) IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Zero-hour policy not preserved'; END IF;
END;
$test$;
RESET ROLE;
UPDATE public.profiles SET cancellation_notice_hours=720 WHERE id='7f000000-0000-4000-8000-000000000003';
SET LOCAL ROLE anon;
DO $test$
BEGIN
 IF (SELECT cancellation_notice_hours FROM public.public_booking_catalog('policy-transaction-test')) IS DISTINCT FROM 720 THEN RAISE EXCEPTION '720-hour policy not preserved'; END IF;
END;
$test$;
RESET ROLE;
DO $test$
BEGIN
 IF EXISTS (
      SELECT 1
      FROM pg_catalog.pg_auth_members AS m
      JOIN pg_catalog.pg_roles AS parent ON parent.oid = m.roleid
      JOIN pg_catalog.pg_roles AS member ON member.oid = m.member
      JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = m.grantor
      WHERE parent.rolname = 'booking_executor'
        AND member.rolname = 'postgres'
        AND grantor.rolname = 'postgres'
    ) OR has_schema_privilege('booking_executor','public','CREATE') THEN
   RAISE EXCEPTION 'Unexpected temporary privileges';
 END IF;
 IF (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid='public.public_booking_catalog(text)'::regprocedure)<>'booking_executor' THEN RAISE EXCEPTION 'Wrong catalog owner'; END IF;
END;
$test$;
ROLLBACK;
SELECT 'PASS: anonymous catalog returns the configured 0/24/720-hour policy; restricted owner preserved; all fixture data rolled back' AS result;
