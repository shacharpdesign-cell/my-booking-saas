-- Additive BARBER behavioral Smart Fill ranking. No external provider or pilot activation.

BEGIN;

CREATE TABLE IF NOT EXISTS public.barber_smart_fill_rankings (
  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  opportunity_id uuid NOT NULL REFERENCES public.smart_fill_opportunities(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE CASCADE,
  ranking_score numeric(6,3) NOT NULL CHECK (ranking_score BETWEEN 0 AND 100),
  preferred_weekday_score numeric(6,3) NOT NULL DEFAULT 0,
  preferred_hour_score numeric(6,3) NOT NULL DEFAULT 0,
  service_preference_score numeric(6,3) NOT NULL DEFAULT 0,
  average_interval_score numeric(6,3) NOT NULL DEFAULT 0,
  recency_score numeric(6,3) NOT NULL DEFAULT 0,
  frequency_score numeric(6,3) NOT NULL DEFAULT 0,
  cancellation_score numeric(6,3) NOT NULL DEFAULT 0,
  waitlist_score numeric(6,3) NOT NULL DEFAULT 0,
  communication_consent boolean NOT NULL DEFAULT false,
  explanation_he text NOT NULL,
  computed_at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  UNIQUE(profile_id, opportunity_id, customer_id)
);

ALTER TABLE public.barber_smart_fill_rankings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS barber_smart_fill_owner ON public.barber_smart_fill_rankings;
CREATE POLICY barber_smart_fill_owner ON public.barber_smart_fill_rankings
  FOR ALL TO authenticated
  USING (profile_id = auth.uid())
  WITH CHECK (profile_id = auth.uid());

REVOKE ALL ON TABLE public.barber_smart_fill_rankings
  FROM PUBLIC, anon, authenticated, authenticator, service_role, booking_api;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.barber_smart_fill_rankings TO authenticated;

CREATE INDEX IF NOT EXISTS barber_smart_fill_ranking_idx
  ON public.barber_smart_fill_rankings(profile_id, opportunity_id, ranking_score DESC, customer_id);

ALTER TABLE public.booking_requests
  ADD COLUMN IF NOT EXISTS customer_id uuid REFERENCES public.customers(id) ON DELETE SET NULL;

ALTER TABLE public.barber_smart_fill_rankings
  ADD COLUMN IF NOT EXISTS next_visit_score numeric(6,3) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS no_show_score numeric(6,3) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS communication_consent boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.barber_smart_fill_rank_customers(p_opportunity_id uuid)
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
SET search_path = pg_catalog
AS $function$
DECLARE
  v_profile_id uuid := phase2_private.current_auth_uid();
  v_opportunity public.smart_fill_opportunities%ROWTYPE;
  v_opportunity_start timestamptz;
  v_opportunity_end timestamptz;
BEGIN
  IF v_profile_id IS NULL THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Authentication required'; END IF;

  SELECT * INTO v_opportunity
  FROM public.smart_fill_opportunities
  WHERE id=p_opportunity_id AND profile_id=v_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Opportunity not found'; END IF;
  IF (SELECT business_type FROM public.profiles WHERE id=v_profile_id) IS DISTINCT FROM 'barber' THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Behavioral Smart Fill is available for barber businesses only';
  END IF;

  v_opportunity_start := (v_opportunity.opportunity_date + v_opportunity.opportunity_start) AT TIME ZONE 'Asia/Jerusalem';
  v_opportunity_end := coalesce((v_opportunity.opportunity_date + v_opportunity.opportunity_end) AT TIME ZONE 'Asia/Jerusalem', v_opportunity_start + make_interval(mins => 30));

  RETURN QUERY
  WITH eligible_customer AS (
    SELECT c.id,c.profile_id,
      COUNT(a.id) FILTER (WHERE a.status='completed') AS completed_count,
      COUNT(a.id) FILTER (WHERE a.status='cancelled') AS cancelled_count,
      COUNT(a.id) FILTER (WHERE a.status='no_show') AS no_show_count,
      MAX(a.start_time) FILTER (WHERE a.status='completed') AS last_completed,
      COUNT(DISTINCT a.service_id) FILTER (WHERE a.status='completed') AS service_diversity
    FROM public.customers c
    LEFT JOIN public.appointments a ON a.customer_id=c.id AND a.profile_id=c.profile_id
    WHERE c.profile_id=v_profile_id
    GROUP BY c.id,c.profile_id
  ),
  appointment_patterns AS (
    SELECT c.id AS customer_id,
      (SELECT AVG(EXTRACT(EPOCH FROM (q.start_time-q.prev_start))/86400)
       FROM (
         SELECT a.start_time,LAG(a.start_time) OVER(PARTITION BY a.customer_id ORDER BY a.start_time) AS prev_start
         FROM public.appointments a
         WHERE a.profile_id=c.profile_id AND a.customer_id=c.id AND a.status='completed'
       ) q
       WHERE q.prev_start IS NOT NULL) AS average_interval_days,
      (SELECT COUNT(*) FROM public.appointments a WHERE a.profile_id=c.profile_id AND a.customer_id=c.id AND a.status='completed') AS booking_frequency,
      (SELECT EXTRACT(ISODOW FROM a.start_time)
       FROM public.appointments a WHERE a.profile_id=c.profile_id AND a.customer_id=c.id AND a.status='completed'
       GROUP BY EXTRACT(ISODOW FROM a.start_time) ORDER BY COUNT(*) DESC, EXTRACT(ISODOW FROM a.start_time) ASC LIMIT 1) AS dominant_weekday,
      (SELECT EXTRACT(HOUR FROM a.start_time AT TIME ZONE 'Asia/Jerusalem')
       FROM public.appointments a WHERE a.profile_id=c.profile_id AND a.customer_id=c.id AND a.status='completed'
       GROUP BY EXTRACT(HOUR FROM a.start_time AT TIME ZONE 'Asia/Jerusalem') ORDER BY COUNT(*) DESC, EXTRACT(HOUR FROM a.start_time AT TIME ZONE 'Asia/Jerusalem') ASC LIMIT 1) AS dominant_hour,
      (SELECT a.service_id
       FROM public.appointments a WHERE a.profile_id=c.profile_id AND a.customer_id=c.id AND a.status='completed'
       GROUP BY a.service_id ORDER BY COUNT(*) DESC,a.service_id ASC LIMIT 1) AS preferred_service_id
    FROM public.customers c
    WHERE c.profile_id=v_profile_id
  ),
  behavioral_scores AS (
    SELECT ec.id AS customer_id,
      ec.completed_count,ec.cancelled_count,ec.no_show_count,
      ec.last_completed,ec.service_diversity,
      ap.average_interval_days,ap.booking_frequency,ap.dominant_weekday,
      ap.dominant_hour,ap.preferred_service_id,
      EXISTS(SELECT 1 FROM public.booking_requests br WHERE br.profile_id=v_profile_id AND br.customer_id=ec.id AND br.status='open' AND br.offer_consent=true) AS waitlist_consent,
      EXISTS(SELECT 1 FROM public.communication_preferences cp WHERE cp.profile_id=v_profile_id AND cp.customer_id=ec.id
             AND cp.smart_growth_consent=true AND cp.marketing_opt_out IS NOT TRUE
             AND (cp.whatsapp_consent=true OR cp.phone_consent=true)) AS communication_consent,
      EXISTS(SELECT 1 FROM public.appointments a
             WHERE a.profile_id=v_profile_id AND a.customer_id=ec.id
               AND a.status='scheduled' AND a.start_time < v_opportunity_end AND a.end_time > v_opportunity_start) AS existing_booking_conflict
    FROM eligible_customer ec
    LEFT JOIN appointment_patterns ap ON ap.customer_id=ec.id
  ),
  scored AS (
    SELECT bs.*,
      CASE WHEN bs.dominant_weekday IS NULL THEN 5
           WHEN bs.dominant_weekday=EXTRACT(ISODOW FROM v_opportunity.opportunity_date::timestamp) THEN 25 ELSE 8 END AS weekday_score,
      CASE WHEN bs.dominant_hour IS NULL THEN 5
           WHEN ABS(bs.dominant_hour-EXTRACT(HOUR FROM v_opportunity.opportunity_start))<=1 THEN 20
           WHEN ABS(bs.dominant_hour-EXTRACT(HOUR FROM v_opportunity.opportunity_start))<=3 THEN 12 ELSE 4 END AS hour_score,
      CASE WHEN bs.preferred_service_id IS NOT NULL AND bs.preferred_service_id=v_opportunity.service_id THEN 25
           WHEN bs.service_diversity IS NULL THEN 5
           WHEN bs.service_diversity=1 THEN 15 ELSE 9 END AS service_score,
      CASE WHEN bs.average_interval_days IS NULL THEN 5
           WHEN bs.last_completed IS NOT NULL AND pg_catalog.clock_timestamp()-bs.last_completed >= make_interval(days=>GREATEST(1,FLOOR(bs.average_interval_days)::integer)) THEN 15 ELSE 8 END AS interval_score,
      CASE WHEN bs.average_interval_days IS NULL OR bs.last_completed IS NULL THEN 3
           ELSE GREATEST(5,15-ABS(EXTRACT(EPOCH FROM (pg_catalog.clock_timestamp()-bs.last_completed))/86400-bs.average_interval_days)/7*5) END AS next_visit_score,
      CASE WHEN bs.last_completed IS NULL THEN 3
           WHEN pg_catalog.clock_timestamp()-bs.last_completed <= interval '30 days' THEN 10
           WHEN pg_catalog.clock_timestamp()-bs.last_completed <= interval '90 days' THEN 7 ELSE 4 END AS recency_score,
      LEAST(15,COALESCE(bs.booking_frequency,0)::numeric*1.5) AS frequency_score,
      CASE WHEN bs.cancelled_count>0 THEN GREATEST(0,5-bs.cancelled_count::numeric) ELSE 5 END AS cancellation_score,
      CASE WHEN bs.no_show_count>0 THEN GREATEST(0,5-bs.no_show_count::numeric) ELSE 5 END AS no_show_score,
      CASE WHEN bs.waitlist_consent THEN 5 ELSE 0 END AS waitlist_score,
      CASE WHEN bs.communication_consent THEN 5 ELSE 0 END AS communication_consent_score
    FROM behavioral_scores bs
  ),
  final_scores AS (
    SELECT s.*,
      (s.weekday_score+s.hour_score+s.service_score+s.interval_score+s.next_visit_score+s.recency_score+s.frequency_score+s.cancellation_score+s.no_show_score+s.waitlist_score+s.communication_consent_score) AS total_score,
      (ABS(HASHTEXT(s.customer_id::text)%1000)::numeric/1000.0) AS tie_break
    FROM scored s
  )
  SELECT fs.customer_id,
         LEAST(88,ROUND(fs.total_score*88.0/120.0+fs.tie_break,1))::numeric(6,3),
         fs.weekday_score::numeric(6,3),fs.hour_score::numeric(6,3),fs.service_score::numeric(6,3),
         fs.interval_score::numeric(6,3),fs.next_visit_score::numeric(6,3),fs.recency_score::numeric(6,3),
         fs.frequency_score::numeric(6,3),fs.cancellation_score::numeric(6,3),fs.no_show_score::numeric(6,3),
         fs.waitlist_score::numeric(6,3),fs.communication_consent_score::numeric(6,3),fs.communication_consent,
         ('ציון התאמה '||round(LEAST(88,fs.total_score*88.0/120.0+fs.tie_break)::numeric,1)::text||'/88: '
          ||CASE WHEN fs.weekday_score>=20 THEN 'היום מתאים לדפוס הביקורים הקבוע. ' ELSE 'היום אינו הדפוס החזק של הלקוח. ' END
          ||CASE WHEN fs.hour_score>=15 THEN 'השעה מתאימה לשעה הקבועה שלו. ' ELSE 'השעה אינה השעה הנפוצה שלו. ' END
          ||CASE WHEN fs.service_score>=20 THEN 'השירות תואם היסטוריית שירות קודמת. ' ELSE 'השירות אינו המאפיין החזק ביותר בהיסטוריה. ' END
          ||CASE WHEN fs.waitlist_score>0 THEN 'יש הסכמה פעילה לרשימת המתנה. ' ELSE 'אין הסכמה לרשימת המתנה. ' END
          ||CASE WHEN fs.communication_consent THEN 'יש הסכמת תקשורת פעילה.' ELSE 'אין הסכמת תקשורת פעילה ולכן לא ניתן להציע.' END)::text
  FROM final_scores fs
  WHERE fs.completed_count>0 AND fs.communication_consent AND NOT fs.existing_booking_conflict
  ORDER BY LEAST(88,fs.total_score*88.0/120.0+fs.tie_break) DESC,fs.completed_count DESC,fs.waitlist_score DESC,fs.customer_id
  LIMIT 5;
END;
$function$;

REVOKE ALL ON FUNCTION public.barber_smart_fill_rank_customers(uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.barber_smart_fill_rank_customers(uuid) TO authenticated, booking_api;

COMMIT;
