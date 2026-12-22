import type { NextConfig } from "next";

const localSupabaseLoopback = /^http:\/\/127\.0\.0\.1:\d+$|^http:\/\/localhost:\d+$/.test(
  process.env.PHASE2_LOCAL_SUPABASE_URL || '',
) ? ' http://127.0.0.1:* http://localhost:*' : '';

const nextConfig: NextConfig = {
  async headers() {
    return [{
      source: '/(.*)',
      headers: [
        { key:'X-Content-Type-Options', value:'nosniff' },
        { key:'Referrer-Policy', value:'no-referrer' },
        { key:'X-Frame-Options', value:'DENY' },
        { key:'Permissions-Policy', value:'camera=(), microphone=(), geolocation=()' },
        { key:'Content-Security-Policy', value:`default-src 'self'; img-src 'self' data: https://images.unsplash.com; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; connect-src 'self' https://*.supabase.co${localSupabaseLoopback}; frame-ancestors 'none'; base-uri 'self'; form-action 'self'` },
      ],
    }];
  },
};

export default nextConfig;
