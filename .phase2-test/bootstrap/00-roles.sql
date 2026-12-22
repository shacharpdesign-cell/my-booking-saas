-- LOCAL DISPOSABLE HARNESS ONLY. No network port is published.
-- Bootstrap roles are intentionally minimal and contain no real credentials.
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE authenticator NOLOGIN NOINHERIT;
CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE ROLE phase2_test NOLOGIN NOINHERIT;

CREATE DATABASE phase2a_pass;
CREATE DATABASE phase2a_extra_appointment;
CREATE DATABASE phase2a_extra_orphan;
CREATE DATABASE phase2b_test;
CREATE DATABASE public_booking_policy_test;
CREATE DATABASE public_booking_policy_correction_test;
CREATE DATABASE public_booking_policy_dependency_test;
CREATE DATABASE public_booking_policy_missing_prerequisite;
CREATE DATABASE phase2b_privilege_drift;
CREATE DATABASE phase2b_custom_role_drift;
CREATE DATABASE phase2b_membership_drift;