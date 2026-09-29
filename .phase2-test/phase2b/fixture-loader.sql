-- Invoked only after the Phase 2B migration has replaced the Phase 2A barrier.
-- The seed itself also checks this precondition and synthetic-only session flag.
SET app.phase2b_fixture_mode = 'synthetic-only';
\i /workspace/docs/phase-2b/fixtures/synthetic-seed.sql