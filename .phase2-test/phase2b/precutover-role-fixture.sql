-- Phase 2B test-only grant fixture. It models the broad server-role baseline
-- that Phase 2B must revoke. It runs only in the disposable phase2b_test DB,
-- after successful Phase 2A assertions and before the Phase 2B migration.
-- No production role grants are changed by this file.
GRANT ALL PRIVILEGES ON public.appointments TO service_role;