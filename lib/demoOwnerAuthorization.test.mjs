import test from 'node:test';
import assert from 'node:assert/strict';
import { isSecureStudioLumaDemoOwner } from './demoOwnerAuthorization.mjs';

test('only exact server-controlled app_metadata authorizes demo owner', () => {
  const userId = '11111111-1111-4111-8111-111111111111';
  assert.equal(isSecureStudioLumaDemoOwner({
    id: userId,
    email: 'studio-luma-demo-owner@staging.test.invalid',
    app_metadata: {
      demo_owner: true,
      demo_business_slug: 'studio-luma-demo',
      demo_environment: 'xcydfltaqgqlfwmhdssd',
      demo_owner_user_id: userId,
    },
  }), true);

  assert.equal(isSecureStudioLumaDemoOwner({
    id: userId,
    email: 'studio-luma-demo-owner@staging.test.invalid',
    user_metadata: {
      demo_owner: true,
      demo_business_slug: 'studio-luma-demo',
      demo_environment: 'xcydfltaqgqlfwmhdssd',
      demo_owner_user_id: userId,
    },
  }), false);

  assert.equal(isSecureStudioLumaDemoOwner({
    id: '22222222-2222-4222-8222-222222222222',
    email: 'ordinary@example.com',
    app_metadata: {
      demo_owner: true,
      demo_business_slug: 'studio-luma-demo',
      demo_environment: 'xcydfltaqgqlfwmhdssd',
      demo_owner_user_id: '22222222-2222-4222-8222-222222222222',
    },
  }), false);
});
