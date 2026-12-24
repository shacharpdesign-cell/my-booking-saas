import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const migrationPath = new URL('../supabase/migrations/20261230000000_ten_phase_platform_foundations.sql', import.meta.url);

test('personal slot lock guard stays executable by booking executor without exposing lock RLS tables', () => {
  const migration = fs.readFileSync(migrationPath, 'utf8');
  assert.match(migration, /CREATE OR REPLACE FUNCTION phase2_private\.guard_personal_slot_lock\(\)[\s\S]*?SECURITY DEFINER[\s\S]*?FROM public\.personal_slot_locks l/);
  assert.match(migration, /GRANT EXECUTE ON FUNCTION phase2_private\.guard_personal_slot_lock\(\) TO booking_executor/);
  assert.doesNotMatch(migration, /GRANT SELECT,?[^;]*personal_slot_locks[^;]*TO booking_executor/i);
});
