import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const directory = new URL('../supabase/migrations/', import.meta.url);

test('branding migration uses a valid version and follows 320 replay-safe order', () => {
  const entries = fs.readdirSync(directory).filter(name => /^\d{14}_.*\.sql$/.test(name)).sort();
  const beauty = entries.find(name => name.startsWith('20261232000000_'));
  const branding = entries.find(name => name.includes('branding_social_storage'));
  assert.ok(beauty, 'BEAUTY migration must remain in the migration set');
  assert.ok(branding, 'branding migration must exist');
  const brandingVersion = branding.slice(0, 14);
  assert.match(brandingVersion, /^20261225\d{6}$/);
  assert.equal(brandingVersion.slice(0, 8), '20261225');
  assert.doesNotMatch(branding, /20261234000000/);
  assert.equal(entries.indexOf(beauty) >= 0, true);
});
