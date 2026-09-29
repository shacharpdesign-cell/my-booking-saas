-- Disposable cluster cleanup after confirming the migration preserved the grant.
REVOKE INSERT, UPDATE ON public.appointments FROM phase2b_unreviewed_writer;
DROP ROLE phase2b_unreviewed_writer;