-- Local release stabilization: allow the trusted server role to execute waitlist capture.
-- Additive only. Do not apply until the normal hosted migration approval gate is satisfied.

GRANT EXECUTE ON FUNCTION public.growth_capture_request_with_offer_consent(
  text,uuid,uuid,text,text,date[],time,time,text,text,boolean,boolean
) TO booking_api;
