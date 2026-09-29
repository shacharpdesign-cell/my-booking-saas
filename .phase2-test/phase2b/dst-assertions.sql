-- Discovers Israel timezone transitions from PostgreSQL rules; no UTC offset is
-- embedded here. Runs only in the future isolated Phase 2B test database.
BEGIN;
CREATE TEMP TABLE phase2_test_jerusalem_transitions ON COMMIT DROP AS
WITH ticks AS MATERIALIZED (
  SELECT tick AS instant
  FROM generate_series(
    TIMESTAMPTZ '2026-01-01 00:00:00+00',
    TIMESTAMPTZ '2027-01-01 00:00:00+00',
    INTERVAL '1 minute'
  ) AS series(tick)
), wall AS (
  SELECT instant,
         instant AT TIME ZONE 'Asia/Jerusalem' AS local_wall,
         extract(epoch FROM (
           (instant AT TIME ZONE 'Asia/Jerusalem') - (instant AT TIME ZONE 'UTC')
         ))::integer AS offset_seconds
  FROM ticks
), changes AS (
  SELECT instant, local_wall, offset_seconds,
         lag(local_wall) OVER (ORDER BY instant) AS previous_local_wall,
         lag(offset_seconds) OVER (ORDER BY instant) AS previous_offset_seconds
  FROM wall
)
SELECT * FROM changes
WHERE previous_offset_seconds IS NOT NULL
  AND offset_seconds <> previous_offset_seconds;

DO $dst_catalog_assertions$
DECLARE
  spring record;
  autumn record;
  gap_label timestamp without time zone;
  fold_label timestamp without time zone;
  possible_count integer;
  resolver_count integer;
BEGIN
  SELECT * INTO spring FROM phase2_test_jerusalem_transitions
  WHERE offset_seconds > previous_offset_seconds ORDER BY instant LIMIT 1;
  SELECT * INTO autumn FROM phase2_test_jerusalem_transitions
  WHERE offset_seconds < previous_offset_seconds ORDER BY instant LIMIT 1;
  IF spring.instant IS NULL OR autumn.instant IS NULL THEN
    RAISE EXCEPTION 'DST test requires PostgreSQL timezone data with spring and autumn transitions for 2026';
  END IF;

  gap_label := spring.previous_local_wall + INTERVAL '1 minute';
  fold_label := autumn.local_wall;

  SELECT count(*) INTO possible_count
  FROM (VALUES (spring.previous_offset_seconds), (spring.offset_seconds)) AS offsets(seconds)
  WHERE ((gap_label - make_interval(secs => seconds)) AT TIME ZONE 'UTC')
        AT TIME ZONE 'Asia/Jerusalem' = gap_label;
  IF possible_count <> 0 THEN
    RAISE EXCEPTION 'DST gap oracle failed: discovered spring local label unexpectedly resolves % ways', possible_count;
  END IF;

  SELECT count(*) INTO possible_count
  FROM (VALUES (autumn.previous_offset_seconds), (autumn.offset_seconds)) AS offsets(seconds)
  WHERE ((fold_label - make_interval(secs => seconds)) AT TIME ZONE 'UTC')
        AT TIME ZONE 'Asia/Jerusalem' = fold_label;
  IF possible_count <> 2 THEN
    RAISE EXCEPTION 'DST fold oracle failed: discovered autumn local label resolves % ways, expected two', possible_count;
  END IF;

  IF to_regprocedure('phase2_private.resolve_jerusalem_label(timestamp without time zone)') IS NULL THEN
    RAISE EXCEPTION 'Phase 2B DST resolver is missing; do not substitute implicit AT TIME ZONE behavior';
  END IF;
  EXECUTE 'SELECT count(*) FROM phase2_private.resolve_jerusalem_label($1)'
    INTO resolver_count USING gap_label;
  IF resolver_count <> 0 THEN
    RAISE EXCEPTION 'Phase 2B resolver accepted a nonexistent local label';
  END IF;
  EXECUTE 'SELECT count(*) FROM phase2_private.resolve_jerusalem_label($1)'
    INTO resolver_count USING fold_label;
  IF resolver_count <> 2 THEN
    RAISE EXCEPTION 'Phase 2B resolver did not identify both instants for an ambiguous local label';
  END IF;

  RAISE NOTICE 'Timezone-rule-derived DST labels passed: gap %, fold %', gap_label, fold_label;
END;
$dst_catalog_assertions$;
COMMIT;