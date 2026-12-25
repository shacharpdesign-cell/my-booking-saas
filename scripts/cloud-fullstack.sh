#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_TEMPLATE="$ROOT_DIR/.phase2-test/supabase-fullstack/supabase/config.toml"
mkdir -p "$ROOT_DIR/.phase2-test/.work"
WORK_DIR="$(mktemp -d "$ROOT_DIR/.phase2-test/.work/cloud-fullstack-XXXXXX")"
trap 'supabase stop --workdir "$WORK_DIR" >/dev/null 2>&1 || true; rm -rf "$WORK_DIR"' EXIT

for name in BOOKING_DATABASE_URL SUPABASE_SERVICE_ROLE_KEY STAGING_SUPABASE_URL PRIVATE_BACKUP_TOKEN; do
  if [[ -n "${!name:-}" ]]; then
    echo "REFUSING hosted credential environment: $name" >&2
    exit 1
  fi
done

docker info >/dev/null
supabase --version

mkdir -p "$WORK_DIR/supabase/migrations"
cp "$CONFIG_TEMPLATE" "$WORK_DIR/supabase/config.toml"
cp "$ROOT_DIR/.phase2-test/supabase-fullstack/bootstrap.sql" "$WORK_DIR/supabase/migrations/20260930192950_isolated_baseline.sql"
cp "$ROOT_DIR"/supabase/migrations/*.sql "$WORK_DIR/supabase/migrations/"

supabase start --workdir "$WORK_DIR" --debug
supabase db reset --workdir "$WORK_DIR" --yes

CONTAINER="supabase_db_booking-fullstack-isolated"
docker ps --filter "name=^/${CONTAINER}$" --format '{{.Names}}' | grep -Fx "$CONTAINER" >/dev/null

docker exec -i "$CONTAINER" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 \
  -c "SELECT count(*) FROM pg_tables WHERE schemaname='public';"

cat <<'SQL' | docker exec -i "$CONTAINER" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1
SET app.pilot_maintenance_mode = 'false';
INSERT INTO public.profiles(
  id,business_name,slug,address,city,business_type,business_status,
  weekly_hours,slot_interval_minutes,cancellation_notice_hours
) VALUES (
  'd3000000-0000-4000-8000-000000000001',
  'Cloud BEAUTY Fixture','cloud-beauty-fixture','Tel Aviv','Tel Aviv',
  'beauty','active',
  '{"0":{"start":"09:00","end":"19:00","is_open":true},"1":{"start":"09:00","end":"19:00","is_open":true},"2":{"start":"09:00","end":"19:00","is_open":true},"3":{"start":"09:00","end":"19:00","is_open":true},"4":{"start":"09:00","end":"19:00","is_open":true},"5":{"start":"09:00","end":"14:00","is_open":true},"6":{"start":"09:00","end":"14:00","is_open":false}}'::jsonb,
  30,24
) ON CONFLICT(id) DO UPDATE SET business_name=excluded.business_name,business_type='beauty',business_status='active';

INSERT INTO public.services(id,profile_id,name,duration_minutes,price,is_active,default_capacity)
VALUES
  ('d3000001-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','Facial',60,220,true,8),
  ('d3000001-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000001','Peeling',75,320,true,8),
  ('d3000001-0000-4000-8000-000000000003','d3000000-0000-4000-8000-000000000001','Manicure',45,160,true,8)
ON CONFLICT(id) DO UPDATE SET profile_id=excluded.profile_id,name=excluded.name,is_active=true;

INSERT INTO public.booking_requests(
  id,profile_id,service_id,customer_name,customer_phone,
  management_token_hash,consent_at,expires_at,status
) VALUES (
  '5bce2f60-43fe-453c-b347-12c976634467',
  'd3000000-0000-4000-8000-000000000001',
  'd3000001-0000-4000-8000-000000000001',
  'Cloud BEAUTY Fixture','0500000000',
  repeat('0',64),clock_timestamp(),clock_timestamp()+interval '1 day','open'
) ON CONFLICT(id) DO NOTHING;

INSERT INTO public.appointments(
  id,profile_id,service_id,customer_name,start_time,end_time,status
) VALUES (
  'dd6c9a8c-b964-402a-85c4-f3aaa6ecedf8',
  'd3000000-0000-4000-8000-000000000001',
  'd3000001-0000-4000-8000-000000000001',
  'Cloud BEAUTY Fixture','2026-12-27 09:00:00+02','2026-12-27 10:00:00+02','scheduled'
) ON CONFLICT(id) DO NOTHING;

INSERT INTO public.availability_offers(
  id,profile_id,waitlist_request_id,service_id,token_hash,status,
  expires_at,accepted_appointment_id,accepted_at
) VALUES (
  '5bdd2f60-43fe-453c-b347-12c976634467',
  'd3000000-0000-4000-8000-000000000001',
  '5bce2f60-43fe-453c-b347-12c976634467',
  'd3000001-0000-4000-8000-000000000001',
  repeat('1',64),'accepted',clock_timestamp()+interval '1 day',
  'dd6c9a8c-b964-402a-85c4-f3aaa6ecedf8',clock_timestamp()
) ON CONFLICT(id) DO UPDATE SET status='accepted',accepted_appointment_id=excluded.accepted_appointment_id;
SQL

docker exec -i "$CONTAINER" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 \
  -f /dev/stdin < "$ROOT_DIR/.phase2-test/beauty-local-sprint-fixture.sql"

PHASE2_LOCAL_DB_CONTAINER="$CONTAINER" node --test "$ROOT_DIR/lib/beautyRealPersistence.test.mjs"

if [[ -n "${NEXT_PUBLIC_SUPABASE_URL:-}" || -n "${NEXT_PUBLIC_SUPABASE_ANON_KEY:-}" ]]; then
  unset NEXT_PUBLIC_SUPABASE_URL NEXT_PUBLIC_SUPABASE_ANON_KEY
fi

STATUS="$(supabase status --workdir "$WORK_DIR" --output env)"
ANON_KEY="$(printf '%s\n' "$STATUS" | sed -n 's/^ANON_KEY=//p' | tr -d '"')"
if [[ -z "$ANON_KEY" ]]; then
  echo "Supabase isolated status did not provide ANON_KEY" >&2
  exit 1
fi

export NEXT_PUBLIC_SUPABASE_URL="http://127.0.0.1:55421"
export NEXT_PUBLIC_SUPABASE_ANON_KEY="$ANON_KEY"
export PHASE2_E2E_DATABASE_URL="postgresql://postgres@127.0.0.1:55422/postgres?sslmode=disable"
export PHASE2_E2E_DATABASE_CA=""
export PHASE2_E2E_RATE_LIMIT_SECRET="$(openssl rand -hex 32)"
export PHASE2_E2E_TRAINER_SESSION_ID="d3300001-0000-4000-8000-000000000001"
export PILOT_MAINTENANCE_MODE="false"

npm run test:trainer-api-e2e -- --reporter=line
