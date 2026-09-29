-- Phase 2B negative test setup only. Creates a privilege path that cannot be
-- removed by revoking service_role's direct grants. The migration must detect
-- it at its final assertion and roll back all DDL/barrier changes.
CREATE ROLE phase2b_inherited_service_grant NOLOGIN;
GRANT ALL PRIVILEGES ON public.appointments TO phase2b_inherited_service_grant;
GRANT phase2b_inherited_service_grant TO service_role;