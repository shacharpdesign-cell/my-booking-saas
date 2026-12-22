import test from 'node:test';
import assert from 'node:assert/strict';
import { createStarterServices, mergeMissingStarterServices } from './onboardingStarterServices.mjs';

for (const type of ['barber','beauty','wellness','trainer']) {
  test(`${type} starter services are inactive drafts owned by the profile`, () => {
    const services = createStarterServices(`profile-${type}`, type);
    assert.ok(services.length >= 2);
    assert.ok(services.every((service) => service.profile_id === `profile-${type}`));
    assert.ok(services.every((service) => service.is_active === false));
  });

  test(`${type} retry does not duplicate existing starter names`, () => {
    const services = createStarterServices(`profile-${type}`, type);
    assert.equal(mergeMissingStarterServices(`profile-${type}`, type, services).length, 0);
  });
}
