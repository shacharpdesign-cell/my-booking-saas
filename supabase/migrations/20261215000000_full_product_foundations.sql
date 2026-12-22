BEGIN;

CREATE TABLE IF NOT EXISTS public.availability_exceptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('closed_day','blocked_hours','vacation','holiday','availability_exception','recurring_exception')),
  starts_on date NOT NULL,
  ends_on date,
  start_time time,
  end_time time,
  weekday smallint CHECK (weekday BETWEEN 1 AND 7),
  recurrence_rule text,
  note text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT availability_exception_range_check CHECK (ends_on IS NULL OR ends_on >= starts_on),
  CONSTRAINT availability_exception_time_check CHECK (
    kind NOT IN ('blocked_hours','availability_exception') OR
    (start_time IS NOT NULL AND end_time IS NOT NULL AND start_time < end_time)
  )
);

CREATE TABLE IF NOT EXISTS public.booking_policies (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  lead_time_minutes integer NOT NULL DEFAULT 0 CHECK (lead_time_minutes BETWEEN 0 AND 10080),
  advance_booking_days integer NOT NULL DEFAULT 90 CHECK (advance_booking_days BETWEEN 1 AND 365),
  buffer_minutes integer NOT NULL DEFAULT 0 CHECK (buffer_minutes BETWEEN 0 AND 240),
  reschedule_notice_hours integer NOT NULL DEFAULT 24 CHECK (reschedule_notice_hours BETWEEN 0 AND 720),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.staff_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  display_name text NOT NULL,
  auth_user_id uuid,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.staff_services (
  staff_id uuid NOT NULL REFERENCES public.staff_members(id) ON DELETE CASCADE,
  service_id uuid NOT NULL REFERENCES public.services(id) ON DELETE CASCADE,
  PRIMARY KEY (staff_id, service_id)
);

CREATE TABLE IF NOT EXISTS public.staff_availability (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  staff_id uuid NOT NULL REFERENCES public.staff_members(id) ON DELETE CASCADE,
  weekday smallint NOT NULL CHECK (weekday BETWEEN 0 AND 6),
  intervals jsonb NOT NULL DEFAULT '[]'::jsonb,
  is_closed boolean NOT NULL DEFAULT false,
  CONSTRAINT staff_availability_intervals_check CHECK (jsonb_typeof(intervals) = 'array')
);

CREATE TABLE IF NOT EXISTS public.customer_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL REFERENCES public.customers(id) ON DELETE CASCADE,
  note text NOT NULL,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.customer_merge_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  retained_customer_id uuid NOT NULL REFERENCES public.customers(id),
  merged_customer_id uuid NOT NULL,
  merged_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  actor_user_id uuid,
  reason text
);

CREATE TABLE IF NOT EXISTS public.appointment_changes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  change_type text NOT NULL CHECK (change_type IN ('rescheduled','cancelled','completed','no_show','status_changed','owner_edit')),
  old_start timestamptz,
  new_start timestamptz,
  old_status text,
  new_status text,
  actor_type text NOT NULL CHECK (actor_type IN ('customer','owner','admin','system')),
  reason text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.appearance_settings (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  template_id text NOT NULL DEFAULT 'barber',
  draft_template_id text,
  accent_color text,
  logo_url text,
  cover_url text,
  gallery jsonb NOT NULL DEFAULT '[]'::jsonb,
  description text,
  published_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT appearance_gallery_is_array CHECK (jsonb_typeof(gallery) = 'array')
);

CREATE TABLE IF NOT EXISTS public.onboarding_progress (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  business_type_done boolean NOT NULL DEFAULT false,
  business_info_done boolean NOT NULL DEFAULT false,
  services_done boolean NOT NULL DEFAULT false,
  hours_done boolean NOT NULL DEFAULT false,
  cancellation_done boolean NOT NULL DEFAULT false,
  appearance_done boolean NOT NULL DEFAULT false,
  completed_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.notification_preferences (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  confirmation_enabled boolean NOT NULL DEFAULT false,
  reminder_enabled boolean NOT NULL DEFAULT false,
  cancellation_enabled boolean NOT NULL DEFAULT false,
  reschedule_enabled boolean NOT NULL DEFAULT false,
  owner_enabled boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.notification_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  event text NOT NULL,
  recipient text NOT NULL,
  channel text NOT NULL CHECK (channel IN ('email','sms','whatsapp','local_test')),
  status text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','delivered','failed','cancelled')),
  idempotency_key text NOT NULL,
  provider_message_id text,
  body text,
  retry_count integer NOT NULL DEFAULT 0,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  delivered_at timestamptz,
  UNIQUE (profile_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS public.payment_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  appointment_id uuid REFERENCES public.appointments(id),
  kind text NOT NULL CHECK (kind IN ('deposit','full','refund','subscription')),
  status text NOT NULL CHECK (status IN ('disabled','pending','captured','refunded','failed','cancelled')),
  amount_minor integer NOT NULL CHECK (amount_minor >= 0),
  currency text NOT NULL DEFAULT 'ILS' CHECK (currency = 'ILS'),
  provider text NOT NULL DEFAULT 'disabled',
  provider_transaction_id text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.subscription_plans (
  id text PRIMARY KEY,
  name text NOT NULL,
  price_minor integer NOT NULL DEFAULT 0 CHECK (price_minor >= 0),
  currency text NOT NULL DEFAULT 'ILS' CHECK (currency = 'ILS'),
  features jsonb NOT NULL DEFAULT '[]'::jsonb,
  is_active boolean NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS public.business_subscriptions (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  plan_id text REFERENCES public.subscription_plans(id),
  status text NOT NULL DEFAULT 'trial_disabled' CHECK (status IN ('trial_disabled','trial','active','past_due','cancelled','disabled')),
  commercial_features_enabled boolean NOT NULL DEFAULT false,
  trial_ends_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.support_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  requester_email text,
  category text NOT NULL,
  subject text NOT NULL,
  body text NOT NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','in_progress','resolved','closed')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE IF NOT EXISTS public.data_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  request_type text NOT NULL CHECK (request_type IN ('export','deletion','correction')),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','processing','completed','rejected')),
  details text,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  completed_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.custom_domains (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  domain text UNIQUE,
  status text NOT NULL DEFAULT 'disabled' CHECK (status IN ('disabled','pending','verified','failed')),
  dns_verified_at timestamptz
);

ALTER TABLE public.availability_exceptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_merge_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointment_changes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appearance_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.onboarding_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.custom_domains ENABLE ROW LEVEL SECURITY;

CREATE POLICY owner_profile_select ON public.profiles FOR SELECT TO authenticated
  USING (id = auth.uid());
CREATE POLICY owner_profile_insert ON public.profiles FOR INSERT TO authenticated
  WITH CHECK (id = auth.uid());
CREATE POLICY owner_profile_update ON public.profiles FOR UPDATE TO authenticated
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

GRANT INSERT (id, business_name, slug, business_type)
  ON public.profiles TO authenticated;
GRANT SELECT (id, business_name, slug, address, city, customer_information, weekly_hours, cancellation_notice_hours, business_type, business_status)
  ON public.profiles TO authenticated;
GRANT UPDATE (business_name, slug, address, city, customer_information, weekly_hours, cancellation_notice_hours)
  ON public.profiles TO authenticated;

CREATE POLICY owner_availability ON public.availability_exceptions FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_booking_policy ON public.booking_policies FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_staff ON public.staff_members FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_staff_services ON public.staff_services FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.staff_members s WHERE s.id = staff_id AND s.profile_id = auth.uid())) WITH CHECK (EXISTS (SELECT 1 FROM public.staff_members s WHERE s.id = staff_id AND s.profile_id = auth.uid()));
CREATE POLICY owner_staff_availability ON public.staff_availability FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.staff_members s WHERE s.id = staff_id AND s.profile_id = auth.uid())) WITH CHECK (EXISTS (SELECT 1 FROM public.staff_members s WHERE s.id = staff_id AND s.profile_id = auth.uid()));
CREATE POLICY owner_support_requests ON public.support_requests FOR ALL TO authenticated USING (profile_id IS NULL OR profile_id = auth.uid()) WITH CHECK (profile_id IS NULL OR profile_id = auth.uid());
CREATE POLICY owner_customer_notes ON public.customer_notes FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_customer_merge ON public.customer_merge_history FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_appointment_changes ON public.appointment_changes FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_appearance ON public.appearance_settings FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_onboarding ON public.onboarding_progress FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_notification_preferences ON public.notification_preferences FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_notification_deliveries ON public.notification_deliveries FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_payments ON public.payment_transactions FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_subscription ON public.business_subscriptions FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_data_requests ON public.data_requests FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());
CREATE POLICY owner_custom_domains ON public.custom_domains FOR ALL TO authenticated USING (profile_id = auth.uid()) WITH CHECK (profile_id = auth.uid());

CREATE OR REPLACE FUNCTION public.customer_reschedule_alternatives(p_token_hash text, p_local_date date)
RETURNS TABLE(local_label text)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_profile_id uuid;
  v_service_id uuid;
  v_slug text;
  v_slot record;
BEGIN
  IF p_token_hash IS NULL OR p_local_date IS NULL OR NOT isfinite(p_local_date) THEN RETURN; END IF;
  SELECT t.appointment_id INTO v_profile_id
  FROM phase2_private.appointment_cancellation_tokens t
  WHERE t.token_hash = p_token_hash;
  IF v_profile_id IS NULL THEN RETURN; END IF;

  SELECT a.profile_id, a.service_id, p.slug
  INTO v_profile_id, v_service_id, v_slug
  FROM public.appointments a
  JOIN public.profiles p ON p.id = a.profile_id
  WHERE a.id = v_profile_id AND a.status = 'scheduled';
  IF v_profile_id IS NULL OR v_service_id IS NULL OR v_slug IS NULL THEN RETURN; END IF;

  FOR v_slot IN SELECT * FROM public.public_available_slots(v_slug, v_service_id, p_local_date) LOOP
    RETURN QUERY SELECT v_slot.local_label::text;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.customer_reschedule_appointment(p_token_hash text, p_local_date date, p_local_start time)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_appointment public.appointments%ROWTYPE;
  v_profile_policy integer;
  v_check record;
  v_start_count bigint;
  v_resolved_start timestamptz;
BEGIN
  IF p_token_hash IS NULL OR p_local_date IS NULL OR p_local_start IS NULL THEN RETURN 'INVALID_INPUT'; END IF;
  SELECT a.* INTO v_appointment
  FROM phase2_private.appointment_cancellation_tokens t
  JOIN public.appointments a ON a.id = t.appointment_id
  WHERE t.token_hash = p_token_hash AND t.expires_at > clock_timestamp() AND a.status = 'scheduled';
  IF NOT FOUND THEN RETURN 'RESCHEDULE_UNAVAILABLE'; END IF;

  SELECT reschedule_notice_hours INTO v_profile_policy
  FROM public.booking_policies WHERE profile_id = v_appointment.profile_id;
  IF v_profile_policy IS NULL THEN v_profile_policy := 24; END IF;

  SELECT count(*), min(r.candidate_instant)
  INTO v_start_count, v_resolved_start
  FROM phase2_private.resolve_jerusalem_label(p_local_date + p_local_start) r;
  IF v_start_count <> 1 THEN RETURN 'INVALID_START'; END IF;
  IF v_resolved_start < clock_timestamp() + make_interval(hours => v_profile_policy) THEN RETURN 'RESCHEDULE_WINDOW_CLOSED'; END IF;

  SELECT * INTO v_check
  FROM phase2_private.validate_slot(v_appointment.profile_id, v_appointment.service_id, v_resolved_start, v_appointment.id);
  IF v_check.result_code <> 'OK' THEN RETURN v_check.result_code; END IF;

  UPDATE public.appointments
  SET start_time = v_resolved_start, end_time = v_check.validated_end_at
  WHERE id = v_appointment.id AND status = 'scheduled';
  IF NOT FOUND THEN RETURN 'RESCHEDULE_UNAVAILABLE'; END IF;

  INSERT INTO public.appointment_changes(profile_id, appointment_id, change_type, old_start, new_start, old_status, new_status, actor_type)
  VALUES (v_appointment.profile_id, v_appointment.id, 'rescheduled', v_appointment.start_time, v_resolved_start, v_appointment.status, 'scheduled', 'customer');
  RETURN 'RESCHEDULED';
EXCEPTION WHEN exclusion_violation THEN
  RETURN 'SLOT_CONFLICT';
WHEN OTHERS THEN
  RETURN 'INTERNAL_ERROR';
END;
$$;

REVOKE ALL ON FUNCTION public.customer_reschedule_alternatives(text,date) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.customer_reschedule_appointment(text,date,time) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_reschedule_alternatives(text,date) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.customer_reschedule_appointment(text,date,time) TO anon, authenticated;

COMMIT;
