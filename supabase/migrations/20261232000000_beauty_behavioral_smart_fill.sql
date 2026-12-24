-- BEAUTY behavioral Smart Fill reuse of the existing appointment, consent and opportunity contracts.

BEGIN;

CREATE OR REPLACE FUNCTION public.beauty_smart_fill_rank_customers(p_opportunity_id uuid)
RETURNS TABLE(
  customer_id uuid,
  ranking_score numeric,
  preferred_weekday_score numeric,
  preferred_hour_score numeric,
  service_preference_score numeric,
  average_interval_score numeric,
  next_visit_score numeric,
  recency_score numeric,
  frequency_score numeric,
  cancellation_score numeric,
  no_show_score numeric,
  waitlist_score numeric,
  communication_consent_score numeric,
  communication_consent boolean,
  explanation_he text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=pg_catalog
AS $function$
DECLARE
  v_profile_id uuid:=phase2_private.current_auth_uid();
  v_opportunity public.smart_fill_opportunities%ROWTYPE;
  v_start timestamptz;
  v_end timestamptz;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Authentication required'; END IF;
  SELECT * INTO v_opportunity FROM public.smart_fill_opportunities WHERE id=p_opportunity_id AND profile_id=v_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Opportunity not found'; END IF;
  IF (SELECT business_type FROM public.profiles WHERE id=v_profile_id) IS DISTINCT FROM 'beauty' THEN
    RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='BEAUTY ranking is available for beauty businesses only';
  END IF;

  v_start:=(v_opportunity.opportunity_date+v_opportunity.opportunity_start) AT TIME ZONE 'Asia/Jerusalem';
  v_end:=coalesce((v_opportunity.opportunity_date+v_opportunity.opportunity_end) AT TIME ZONE 'Asia/Jerusalem',v_start+interval '30 minutes');

  RETURN QUERY
  WITH patterns AS (
    SELECT c.id AS customer_id,
      COUNT(a.id) FILTER(WHERE a.status='completed') AS completed_count,
      COUNT(a.id) FILTER(WHERE a.status='cancelled') AS cancelled_count,
      COUNT(a.id) FILTER(WHERE a.status='no_show') AS no_show_count,
      MAX(a.start_time) FILTER(WHERE a.status='completed') AS last_completed,
      (SELECT AVG(EXTRACT(EPOCH FROM(q.start_time-q.prev_start))/86400)
       FROM (SELECT x.start_time,LAG(x.start_time) OVER(PARTITION BY x.customer_id ORDER BY x.start_time) AS prev_start
             FROM public.appointments x
             WHERE x.profile_id=c.profile_id AND x.customer_id=c.id AND x.status='completed') q
       WHERE q.prev_start IS NOT NULL) AS average_interval,
      EXISTS(SELECT 1 FROM public.appointments x WHERE x.profile_id=v_profile_id AND x.customer_id=c.id AND x.status='scheduled' AND x.start_time<v_end AND x.end_time>v_start) AS conflict,
      EXISTS(SELECT 1 FROM public.booking_requests br WHERE br.profile_id=v_profile_id AND br.customer_id=c.id AND br.status='open' AND br.offer_consent=true) AS waitlist_consent,
      EXISTS(SELECT 1 FROM public.communication_preferences cp WHERE cp.profile_id=v_profile_id AND cp.customer_id=c.id AND cp.smart_growth_consent=true AND cp.marketing_opt_out IS NOT TRUE AND (cp.whatsapp_consent=true OR cp.phone_consent=true)) AS communication_consent
    FROM public.customers c
    LEFT JOIN public.appointments a ON a.customer_id=c.id AND a.profile_id=c.profile_id
    WHERE c.profile_id=v_profile_id
    GROUP BY c.id
  ), scored AS (
    SELECT p.*,
      CASE WHEN (SELECT count(*) FROM public.appointments a WHERE a.customer_id=p.customer_id AND a.status='completed' AND EXTRACT(ISODOW FROM(a.start_time AT TIME ZONE 'Asia/Jerusalem'))=EXTRACT(ISODOW FROM v_opportunity.opportunity_date::timestamp))>0 THEN 25 ELSE 8 END AS weekday_score,
      CASE WHEN (SELECT min(abs(EXTRACT(HOUR FROM(a.start_time AT TIME ZONE 'Asia/Jerusalem'))-EXTRACT(HOUR FROM v_opportunity.opportunity_start))) FROM public.appointments a WHERE a.customer_id=p.customer_id AND a.status='completed')<=1 THEN 20 WHEN (SELECT min(abs(EXTRACT(HOUR FROM(a.start_time AT TIME ZONE 'Asia/Jerusalem'))-EXTRACT(HOUR FROM v_opportunity.opportunity_start))) FROM public.appointments a WHERE a.customer_id=p.customer_id AND a.status='completed')<=3 THEN 12 ELSE 4 END AS hour_score,
      CASE WHEN EXISTS(SELECT 1 FROM public.appointments a WHERE a.customer_id=p.customer_id AND a.status='completed' AND a.service_id=v_opportunity.service_id) THEN 25 ELSE 9 END AS service_score,
      CASE WHEN p.average_interval IS NULL THEN 5 WHEN p.last_completed IS NOT NULL AND clock_timestamp()-p.last_completed>=make_interval(days=>GREATEST(1,FLOOR(p.average_interval)::integer)) THEN 15 ELSE 8 END AS interval_score,
      CASE WHEN p.average_interval IS NULL OR p.last_completed IS NULL THEN 3 ELSE GREATEST(5,15-ABS(EXTRACT(EPOCH FROM(clock_timestamp()-p.last_completed))/86400-p.average_interval)/7*5) END AS next_visit_score,
      CASE WHEN p.last_completed IS NULL THEN 3 WHEN clock_timestamp()-p.last_completed<=interval '30 days' THEN 10 WHEN clock_timestamp()-p.last_completed<=interval '90 days' THEN 7 ELSE 4 END AS recency_score,
      LEAST(15,p.completed_count::numeric*1.5) AS frequency_score,
      CASE WHEN p.cancelled_count>0 THEN GREATEST(0,5-p.cancelled_count::numeric) ELSE 5 END AS cancellation_score,
      CASE WHEN p.no_show_count>0 THEN GREATEST(0,5-p.no_show_count::numeric) ELSE 5 END AS no_show_score,
      CASE WHEN p.waitlist_consent THEN 5 ELSE 0 END AS waitlist_score,
      CASE WHEN p.communication_consent THEN 5 ELSE 0 END AS consent_score
    FROM patterns p
  ), final AS (
    SELECT s.*,(s.weekday_score+s.hour_score+s.service_score+s.interval_score+s.next_visit_score+s.recency_score+s.frequency_score+s.cancellation_score+s.no_show_score+s.waitlist_score+s.consent_score) AS raw_score,
      (ABS(HASHTEXT(s.customer_id::text)%1000)::numeric/1000.0) AS tie_break
    FROM scored s
  )
  SELECT f.customer_id,
    LEAST(88,round(f.raw_score*88.0/120.0+f.tie_break,1))::numeric(6,3),
    f.weekday_score::numeric(6,3),f.hour_score::numeric(6,3),f.service_score::numeric(6,3),f.interval_score::numeric(6,3),f.next_visit_score::numeric(6,3),f.recency_score::numeric(6,3),f.frequency_score::numeric(6,3),f.cancellation_score::numeric(6,3),f.no_show_score::numeric(6,3),f.waitlist_score::numeric(6,3),f.consent_score::numeric(6,3),f.communication_consent,
    ('ציון התאמה '||round(LEAST(88,f.raw_score*88.0/120.0+f.tie_break)::numeric,1)::text||'/88: '
      ||CASE WHEN f.weekday_score>=20 THEN 'היום מתאים לדפוס התורים הקבוע. ' ELSE 'היום אינו הדפוס החזק של הלקוח. ' END
      ||CASE WHEN f.hour_score>=15 THEN 'השעה מתאימה לשעה הקבועה שלו. ' ELSE 'השעה אינה השעה הנפוצה שלו. ' END
      ||CASE WHEN f.service_score>=20 THEN 'הטיפול תואם טיפולים קודמים. ' ELSE 'הטיפול אינו המאפיין החזק בהיסטוריה. ' END
      ||CASE WHEN f.waitlist_score>0 THEN 'יש הסכמה פעילה לקבל הצעות. ' ELSE 'אין הסכמה לרשימת המתנה. ' END
      ||CASE WHEN f.communication_consent THEN 'יש הסכמת תקשורת פעילה.' ELSE 'אין הסכמת תקשורת פעילה ולכן לא ניתן להציע.' END)::text
  FROM final f
  WHERE f.completed_count>0 AND f.communication_consent AND NOT f.conflict
  ORDER BY LEAST(88,f.raw_score*88.0/120.0+f.tie_break) DESC,f.completed_count DESC,f.customer_id
  LIMIT 5;
END;
$function$;

REVOKE ALL ON FUNCTION public.beauty_smart_fill_rank_customers(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.beauty_smart_fill_rank_customers(uuid) TO authenticated,booking_api;

COMMIT;
