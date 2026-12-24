import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

 test('public booking accepts complete PostgreSQL UUID values including Beauty IDs', () => {
  const route = fs.readFileSync(new URL('../app/api/bookings/route.js', import.meta.url), 'utf8');
  assert.match(route, /\[0-9a-f\]\{8\}-\[0-9a-f\]\{4\}-\[0-9a-f\]\{4\}-\[0-9a-f\]\{4\}-\[0-9a-f\]\{12\}/);
  assert.match(route, /const uuidPattern/);
});

test('profile migration grants only explicit owner-editable branding and business columns', () => {
  const migration = fs.readFileSync(new URL('../supabase/migrations/20261225100000_branding_social_storage.sql', import.meta.url), 'utf8');
  for (const column of ['business_name','address','city','customer_information','accent_color','business_description','logo_url','cover_url','instagram_url','facebook_url','google_review_url']) assert.match(migration, new RegExp(column));
  assert.doesNotMatch(migration, /GRANT UPDATE ON TABLE public\.profiles TO authenticated/);
  const grantSection = migration.match(/GRANT UPDATE \([^;]+\) ON public\.profiles TO authenticated;/)?.[0] || '';
  assert.doesNotMatch(grantSection, /business_status|business_type|slug/);
  assert.match(grantSection, /weekly_hours/);
  assert.match(grantSection, /cancellation_notice_hours/);
});
