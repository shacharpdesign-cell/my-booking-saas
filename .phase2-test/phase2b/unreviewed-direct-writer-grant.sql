-- Phase 2B negative test: an unknown role has direct appointment DML.
-- The migration must fail closed without revoking this third-party grant.
CREATE ROLE phase2b_unreviewed_writer NOLOGIN;
GRANT INSERT, UPDATE ON public.appointments TO phase2b_unreviewed_writer;