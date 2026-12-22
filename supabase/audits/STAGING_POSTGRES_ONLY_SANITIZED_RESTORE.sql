-- STAGING-ONLY PostgreSQL 17.11 postgres-only baseline restore wrapper.
-- The original sanitized baseline is never edited. Run with a hash-verified
-- mechanically transformed copy that replaces only the precreated phase2_private block.

BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

GRANT booking_executor TO postgres
  WITH INHERIT FALSE, SET TRUE
  GRANTED BY postgres;
GRANT USAGE, CREATE ON SCHEMA public TO booking_executor;

CREATE SCHEMA IF NOT EXISTS phase2_private;
ALTER SCHEMA phase2_private OWNER TO postgres;
GRANT USAGE, CREATE ON SCHEMA phase2_private TO booking_executor;

\ir :baseline

-- Reapply only the baseline's intended function ACLs. The dump runner is
-- postgres, not the owner of booking_executor SECURITY DEFINER functions.
SET LOCAL ROLE booking_executor;
REVOKE ALL ON FUNCTION phase2_private.create_appointment(uuid,uuid,date,time without time zone,text,text,uuid,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.guard_pilot_writes() FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.guard_pilot_writes() TO postgres;
REVOKE ALL ON FUNCTION phase2_private.pilot_writes_enabled() FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.resolve_jerusalem_label(timestamp without time zone) FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.resolve_opening_window(uuid,date) FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION phase2_private.validate_slot(uuid,uuid,timestamp with time zone,uuid) FROM PUBLIC, anon, authenticated, booking_api, service_role;
REVOKE ALL ON FUNCTION public.booking_create(text,uuid,date,time without time zone,text,text,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.booking_create(text,uuid,date,time without time zone,text,text,text) TO booking_api;
REVOKE ALL ON FUNCTION public.booking_create_with_customer_hub(text,uuid,date,time without time zone,text,text,text,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.booking_create_with_customer_hub(text,uuid,date,time without time zone,text,text,text,text) TO booking_api;
REVOKE ALL ON FUNCTION public.consume_booking_rate_limit(text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.consume_booking_rate_limit(text) TO booking_api;
REVOKE ALL ON FUNCTION public.customer_appointment_management(text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.customer_appointment_management(text) TO booking_api;
REVOKE ALL ON FUNCTION public.customer_cancel_appointment(text,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.customer_cancel_appointment(text,text) TO booking_api;
REVOKE ALL ON FUNCTION public.customer_hub_appointments(text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.customer_hub_appointments(text) TO booking_api;
REVOKE ALL ON FUNCTION public.customer_hub_cancel_appointment(text,uuid,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.customer_hub_cancel_appointment(text,uuid,text) TO booking_api;
REVOKE ALL ON FUNCTION public.owner_create_appointment(uuid,date,time without time zone,text,text,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.owner_create_appointment(uuid,date,time without time zone,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.owner_reschedule_appointment(uuid,uuid,date,time without time zone) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.owner_reschedule_appointment(uuid,uuid,date,time without time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.owner_transition_appointment(uuid,text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.owner_transition_appointment(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.public_available_slots(text,uuid,date) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.public_available_slots(text,uuid,date) TO anon, authenticated;
REVOKE ALL ON FUNCTION public.public_booking_catalog(text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.public_booking_catalog(text) TO PUBLIC, anon, authenticated, service_role;
RESET ROLE;

-- Functions owned by postgres retain their postgres-grantor ACLs.
REVOKE ALL ON FUNCTION phase2_private.lock_customer(uuid,text,uuid) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.lock_customer(uuid,text,uuid) TO booking_executor;
REVOKE ALL ON FUNCTION phase2_private.lock_profile_by_id(uuid) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.lock_profile_by_id(uuid) TO booking_executor;
REVOKE ALL ON FUNCTION phase2_private.lock_profile_by_slug(text) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.lock_profile_by_slug(text) TO booking_executor;
REVOKE ALL ON FUNCTION phase2_private.lock_service_rows(uuid,uuid[]) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION phase2_private.lock_service_rows(uuid,uuid[]) TO booking_executor;
REVOKE ALL ON FUNCTION public.phase2a_weekly_hours_valid(jsonb) FROM PUBLIC, anon, authenticated, booking_api, service_role;
GRANT EXECUTE ON FUNCTION public.phase2a_weekly_hours_valid(jsonb) TO authenticated, service_role, booking_executor;

REVOKE USAGE ON SCHEMA public FROM booking_executor;
REVOKE CREATE ON SCHEMA public, phase2_private FROM booking_executor;
GRANT USAGE ON SCHEMA phase2_private TO booking_executor;
REVOKE booking_executor FROM postgres GRANTED BY postgres;

DO $verify$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_auth_members AS membership
    JOIN pg_catalog.pg_roles AS parent ON parent.oid = membership.roleid
    JOIN pg_catalog.pg_roles AS member ON member.oid = membership.member
    JOIN pg_catalog.pg_roles AS grantor ON grantor.oid = membership.grantor
    WHERE parent.rolname = 'booking_executor'
      AND member.rolname = 'postgres'
      AND grantor.rolname = 'postgres'
  ) THEN
    RAISE EXCEPTION 'Postgres-only restore cleanup failed: temporary SET edge remains';
  END IF;

  IF pg_catalog.has_schema_privilege('booking_executor', 'public', 'CREATE')
     OR pg_catalog.has_schema_privilege('booking_executor', 'phase2_private', 'CREATE')
     OR NOT pg_catalog.has_schema_privilege('booking_executor', 'phase2_private', 'USAGE') THEN
    RAISE EXCEPTION 'Postgres-only restore cleanup failed: schema privileges differ from baseline';
  END IF;
END;
$verify$;

COMMIT;
