-- Disposable role cleanup after membership rollback assertions.
REVOKE authenticated FROM phase2b_auth_impersonator;
DROP ROLE phase2b_auth_impersonator;