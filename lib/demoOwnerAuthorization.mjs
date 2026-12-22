export const STUDIO_LUMA_DEMO_PROJECT_REF = 'xcydfltaqgqlfwmhdssd';
export const STUDIO_LUMA_DEMO_SLUG = 'studio-luma-demo';
export const STUDIO_LUMA_DEMO_EMAIL = 'studio-luma-demo-owner@staging.test.invalid';

export function isSecureStudioLumaDemoOwner(user) {
  const metadata = user?.app_metadata;
  return metadata?.demo_owner === true
    && metadata?.demo_business_slug === STUDIO_LUMA_DEMO_SLUG
    && metadata?.demo_environment === STUDIO_LUMA_DEMO_PROJECT_REF
    && metadata?.demo_owner_user_id === user.id
    && user.email === STUDIO_LUMA_DEMO_EMAIL;
}
