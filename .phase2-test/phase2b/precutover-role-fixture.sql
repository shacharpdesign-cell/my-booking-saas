-- Phase 2B test-only grant fixture. It models the broad server-role baseline
-- that Phase 2B must revoke. It runs only in the disposable phase2b_test DB,
-- after successful Phase 2A assertions and before the Phase 2B migration.
-- No production role grants are changed by this file.
CREATE ROLE supabase_privileged_role
	NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE supabase_etl_admin
	LOGIN INHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE REPLICATION BYPASSRLS;
GRANT pg_monitor, pg_read_all_data, supabase_privileged_role
	TO supabase_etl_admin WITH INHERIT TRUE, SET TRUE;

GRANT ALL PRIVILEGES ON public.appointments TO service_role;