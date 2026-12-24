DO $body$
DECLARE i integer;
BEGIN
  FOR i IN 1..120 LOOP
    INSERT INTO public.customers(id,profile_id,name,normalized_phone)
    VALUES(
      md5('beauty-customer-'||i)::uuid,
      'd3000000-0000-4000-8000-000000000001',
      'BEAUTY CUSTOMER '||lpad(i::text,3,'0'),
      '+972590'||lpad(i::text,6,'0')
    ) ON CONFLICT(profile_id,normalized_phone) DO NOTHING;
  END LOOP;
END
$body$;

WITH c AS (
  SELECT id,name,normalized_phone,row_number() OVER(ORDER BY id) rn
  FROM public.customers
  WHERE profile_id='d3000000-0000-4000-8000-000000000001'
), d AS (
  SELECT generate_series(1,800) n
)
INSERT INTO public.appointments(
  id,profile_id,service_id,customer_id,customer_name,customer_phone,
  start_time,end_time,status,duration_minutes_snapshot,price_snapshot
)
SELECT
  md5('beauty-appointment-'||n)::uuid,
  'd3000000-0000-4000-8000-000000000001',
  CASE
    WHEN n%3=0 THEN 'd3000001-0000-4000-8000-000000000003'::uuid
    WHEN n%3=1 THEN 'd3000001-0000-4000-8000-000000000001'::uuid
    ELSE 'd3000001-0000-4000-8000-000000000002'::uuid
  END,
  c.id,c.name,c.normalized_phone,
  ('2026-01-01 09:00:00+02'::timestamptz+(n-1||' days')::interval),
  ('2026-01-01 09:00:00+02'::timestamptz+(n-1||' days')::interval)+(CASE WHEN n%3=0 THEN 75 ELSE 60 END||' minutes')::interval,
  CASE WHEN n%25=0 THEN 'cancelled' WHEN n%31=0 THEN 'no_show' ELSE 'completed' END,
  CASE WHEN n%3=0 THEN 75 ELSE 60 END,
  CASE WHEN n%3=0 THEN 320 ELSE 220 END
FROM d JOIN c ON c.rn=((d.n-1)%120)+1
ON CONFLICT(id) DO NOTHING;
