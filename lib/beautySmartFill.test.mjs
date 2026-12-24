import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const migrationUrl=new URL('../supabase/migrations/20261232000000_beauty_behavioral_smart_fill.sql',import.meta.url);

test('BEAUTY ranking reuses opportunity and consent contracts',()=>{
  const sql=fs.readFileSync(migrationUrl,'utf8');
  assert.match(sql,/public\.beauty_smart_fill_rank_customers/);
  assert.match(sql,/average_interval/);
  assert.match(sql,/communication_consent/);
  assert.match(sql,/NOT f\.conflict/);
  assert.match(sql,/IS DISTINCT FROM 'beauty'/);
});
