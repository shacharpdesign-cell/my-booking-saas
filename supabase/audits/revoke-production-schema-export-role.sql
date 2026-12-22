\set ON_ERROR_STOP on

SELECT EXISTS (
  SELECT 1 FROM pg_catalog.pg_roles
  WHERE rolname = 'booking_schema_export_ro'
) AS export_role_exists \gset
\if :export_role_exists
\else
\echo 'Export role does not exist; nothing to revoke.'
\quit
\endif

BEGIN;
REVOKE ALL PRIVILEGES ON DATABASE postgres FROM booking_schema_export_ro;
REVOKE ALL PRIVILEGES ON SCHEMA public, phase2_private
  FROM booking_schema_export_ro;
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public, phase2_private
  FROM booking_schema_export_ro;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public, phase2_private
  FROM booking_schema_export_ro;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public, phase2_private
  FROM booking_schema_export_ro;
COMMIT;

DROP ROLE booking_schema_export_ro;
