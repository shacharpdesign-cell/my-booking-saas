-- Test-container cleanup only after rollback assertions prove the injected grant
-- survived the failed transaction. This file is never run outside the disposable
-- one-command container lifecycle.
REVOKE phase2b_inherited_service_grant FROM service_role;
REVOKE ALL PRIVILEGES ON public.appointments FROM phase2b_inherited_service_grant;
DROP ROLE phase2b_inherited_service_grant;
