-- Phase 2B membership-drift negative test only. NOINHERIT prevents automatic
-- ACL use, but this role could SET ROLE authenticated and then use its
-- owner-scoped SELECT grants. Phase 2B must reject that transitive membership.
CREATE ROLE phase2b_auth_impersonator NOLOGIN NOINHERIT;
GRANT authenticated TO phase2b_auth_impersonator;