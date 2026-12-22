import type { MetadataRoute } from 'next';

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: 'MyBooking',
    short_name: 'MyBooking',
    description: 'ניהול תורים, לקוחות ומועדונים',
    start_url: '/panel',
    scope: '/',
    display: 'standalone',
    background_color: '#ffffff',
    theme_color: '#B77967',
    lang: 'he',
    orientation: 'portrait-primary',
    icons: [
      {
        src: '/mybooking-icon.svg',
        sizes: 'any',
        type: 'image/svg+xml',
        purpose: 'any',
      },
      {
        src: '/mybooking-maskable.svg',
        sizes: 'any',
        type: 'image/svg+xml',
        purpose: 'maskable',
      },
    ],
  };
}
