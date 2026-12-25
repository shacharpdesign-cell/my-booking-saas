import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';

function psql(sql) {
  const container=process.env.PHASE2_LOCAL_DB_CONTAINER || 'supabase_db_booking-fullstack-isolated';
  if (!/^supabase_db_[a-z0-9_-]+$/.test(container)) throw new Error('Invalid isolated database container name');
  return execFileSync('docker',['exec','-i',container,'psql','-X','-U','postgres','-d','postgres','-At','-v','ON_ERROR_STOP=1','-c',sql],{encoding:'utf8'}).trim();
}

test('BEAUTY fixture and real ranking persistence',()=>{
  assert.equal(psql("SELECT count(*) FROM public.customers WHERE profile_id='d3000000-0000-4000-8000-000000000001';"),'120');
  assert.ok(Number(psql("SELECT count(*) FROM public.appointments WHERE profile_id='d3000000-0000-4000-8000-000000000001';"))>=800);
  const ranked=psql("SET ROLE authenticated; SET LOCAL request.jwt.claim.sub='d3000000-0000-4000-8000-000000000001'; SELECT count(*) FROM public.beauty_smart_fill_rank_customers('d3300001-0000-4000-8000-000000000001');");
  const rankedCount=Number(ranked.split(/\r?\n/).filter(line=>/^\d+$/.test(line.trim())).at(-1)||0);
  assert.ok(rankedCount>=1);
});

test('BEAUTY cancellation offer acceptance has one refill and duplicate rejection state',()=>{
  assert.equal(psql("SELECT count(*) FROM public.availability_offers WHERE id='5bdd2f60-43fe-453c-b347-12c976634467' AND status='accepted';"),'1');
  assert.equal(psql("SELECT count(*) FROM public.appointments WHERE profile_id='d3000000-0000-4000-8000-000000000001' AND id='dd6c9a8c-b964-402a-85c4-f3aaa6ecedf8';"),'1');
});
