-- Invoked only after the Phase 2B migration has replaced the Phase 2A barrier.
-- The seed itself also checks this precondition and synthetic-only session flag.
DO $pilot_gate_fixture_assertion$
DECLARE
	pilot_gate_closed boolean;
	profile_update_blocked boolean := false;
BEGIN
	SELECT count(*) = 1 AND pg_catalog.bool_and(NOT writes_enabled)
	INTO pilot_gate_closed
	FROM phase2_private.pilot_control
	WHERE singleton;
	IF NOT COALESCE(pilot_gate_closed, false) THEN
		RAISE EXCEPTION 'Pilot gate fixture failed: pilot writes must default closed';
	END IF;
	BEGIN
		UPDATE public.profiles SET business_name=business_name
		WHERE id='a2000000-0000-4000-8000-000000000001';
	EXCEPTION WHEN SQLSTATE '55000' THEN
		profile_update_blocked := true;
	END;
	IF NOT profile_update_blocked THEN
		RAISE EXCEPTION 'Pilot gate fixture failed: direct owner profile writes remained enabled';
	END IF;
END;
$pilot_gate_fixture_assertion$;

UPDATE phase2_private.pilot_control
SET writes_enabled=true, updated_at=clock_timestamp()
WHERE singleton;

SET app.phase2b_fixture_mode = 'synthetic-only';
\i /workspace/docs/phase-2b/fixtures/synthetic-seed.sql