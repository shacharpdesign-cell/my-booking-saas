import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const envPath=new URL('../.env.local',import.meta.url);
const signupPath=new URL('../app/api/auth/signup/route.js',import.meta.url);

test('isolated local Auth environment remains explicit and signup admin confirmation is scoped',()=>{
  const env=fs.readFileSync(envPath,'utf8');
  assert.match(env,/^NEXT_PUBLIC_SUPABASE_URL=http:\/\/127\.0\.0\.1:55421$/m);
  assert.match(env,/^PHASE2_LOCAL_SUPABASE_URL=http:\/\/127\.0\.0\.1:55421$/m);

  const signup=fs.readFileSync(signupPath,'utf8');
  assert.match(signup,/const url=process\.env\.NEXT_PUBLIC_SUPABASE_URL/);
  assert.match(signup,/email_confirm:true/);
  assert.match(signup,/SUPABASE_SERVICE_ROLE_KEY/);
});
