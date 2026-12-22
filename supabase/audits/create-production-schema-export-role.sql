BEGIN;
DO $provision$
DECLARE
  v_valid_until timestamptz := pg_catalog.clock_timestamp() + interval '24 hours';
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'booking_schema_export_ro'
  ) THEN
    RAISE EXCEPTION 'Refusing to alter existing booking_schema_export_ro role';
  END IF;

  EXECUTE pg_catalog.format(
    'CREATE ROLE booking_schema_export_ro LOGIN NOSUPERUSER NOCREATEDB ' ||
    'NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS ' ||
    'CONNECTION LIMIT 1 VALID UNTIL %L',
    v_valid_until
  );
END
$provision$;

GRANT CONNECT ON DATABASE postgres TO booking_schema_export_ro;
GRANT USAGE ON SCHEMA public, phase2_private
  TO booking_schema_export_ro;
ALTER ROLE booking_schema_export_ro
  SET default_transaction_read_only = on;
COMMIT;
