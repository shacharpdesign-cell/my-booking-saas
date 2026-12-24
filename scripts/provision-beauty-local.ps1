$ErrorActionPreference='Stop'
Set-Location 'C:\Users\shach\my-booking-saas'
$container='supabase_db_booking-fullstack-isolated'
$sql=@'
INSERT INTO auth.users(id,email,encrypted_password,aud,role,email_confirmed_at,created_at,updated_at)
VALUES ('d3000000-0000-4000-8000-000000000001','beauty-owner@example.test',crypt('BeautyLocal2026!',gen_salt('bf')),'authenticated','authenticated',clock_timestamp(),clock_timestamp(),clock_timestamp())
ON CONFLICT(id) DO UPDATE SET email=excluded.email,email_confirmed_at=excluded.email_confirmed_at;
INSERT INTO public.profiles(id,business_name,slug,address,business_type,business_status,weekly_hours,slot_interval_minutes,cancellation_notice_hours)
VALUES ('d3000000-0000-4000-8000-000000000001','BEAUTY Local Studio','beauty-local-sprint','Tel Aviv, Israel','beauty','active','{"0":{"start":"09:00","end":"19:00","is_open":true},"1":{"start":"09:00","end":"19:00","is_open":true},"2":{"start":"09:00","end":"19:00","is_open":true},"3":{"start":"09:00","end":"19:00","is_open":true},"4":{"start":"09:00","end":"19:00","is_open":true},"5":{"start":"09:00","end":"14:00","is_open":true},"6":{"start":"09:00","end":"14:00","is_open":false}}',30,24)
ON CONFLICT(id) DO UPDATE SET business_name=excluded.business_name,business_type='beauty',business_status='active',slug='beauty-local-sprint';
INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active,default_capacity)
VALUES
('d3000001-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','Classic Facial',60,220,true,8),
('d3000001-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000001','Signature Manicure',45,160,true,8),
('d3000001-0000-4000-8000-000000000003','d3000000-0000-4000-8000-000000000001','Facial Peeling',75,320,true,8)
ON CONFLICT(id) DO UPDATE SET profile_id=excluded.profile_id,name=excluded.name,duration_minutes=excluded.duration_minutes,price=excluded.price,is_active=true;
DO $beauty$
DECLARE i integer;
BEGIN
  FOR i IN 1..120 LOOP
    INSERT INTO public.customers(id,profile_id,name,normalized_phone)
    VALUES((format('d310%04s-0000-4000-8000-000000000000',i::text))::uuid,'d3000000-0000-4000-8000-000000000001',format('BEAUTY CUSTOMER %03s',i),'+972590'||lpad(i::text,6,'0'))
    ON CONFLICT(profile_id,normalized_phone) DO NOTHING;
  END LOOP;
END
$beauty$;
WITH c AS (
  SELECT id,name,normalized_phone,row_number() OVER(ORDER BY id) rn FROM public.customers WHERE profile_id='d3000000-0000-4000-8000-000000000001'
), d AS (SELECT generate_series(1,800) n)
INSERT INTO public.appointments(id,profile_id,service_id,customer_id,customer_name,customer_phone,start_time,end_time,status,duration_minutes_snapshot,price_snapshot)
SELECT (format('d320%04s-0000-4000-8000-000000000000',n::text))::uuid,
'd3000000-0000-4000-8000-000000000001',
CASE WHEN n%3=0 THEN 'd3000001-0000-4000-8000-000000000003' WHEN n%3=1 THEN 'd3000001-0000-4000-8000-000000000001' ELSE 'd3000001-0000-4000-8000-000000000002' END,
c.id,c.name,c.normalized_phone,
'2026-01-01 09:00:00+02'::timestamptz + ((n*36)||' minutes')::interval,
'2026-01-01 10:00:00+02'::timestamptz + ((n*36)||' minutes')::interval,
CASE WHEN n%25=0 THEN 'cancelled' WHEN n%31=0 THEN 'no_show' ELSE 'completed' END,
CASE WHEN n%3=0 THEN 75 ELSE 60 END,
CASE WHEN n%3=0 THEN 320 ELSE 220 END
FROM d JOIN c ON c.rn=((d.n-1)%120)+1
ON CONFLICT(id) DO NOTHING;
'@
$sql | docker exec -i $container psql -U postgres -d postgres -v ON_ERROR_STOP=1
Write-Output 'PASS beauty-local-sprint provisioned'