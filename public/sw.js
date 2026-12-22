const CACHEABLE_STATIC_PREFIXES = ['/mybooking-', '/logo.png'];

self.addEventListener('install', (event) => {
  event.waitUntil(self.skipWaiting());
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', (event) => {
  let payload = {};
  if (event.data) {
    try {
      payload = event.data.json();
    } catch {
      payload = { title: 'MyBooking', body: event.data.text() };
    }
  }

  const title = String(payload.title || 'MyBooking').slice(0, 80);
  const body = String(payload.body || '').slice(0, 240);
  const url = typeof payload.url === 'string' && payload.url.startsWith('/panel')
    ? payload.url
    : '/panel';

  event.waitUntil(self.registration.showNotification(title, {
    body,
    icon: '/mybooking-icon.svg',
    badge: '/mybooking-maskable.svg',
    tag: String(payload.tag || 'mybooking').slice(0, 80),
    renotify: true,
    data: { url },
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const url = event.notification?.data?.url || '/panel';
  event.waitUntil((async () => {
    const target = new URL(url, self.location.origin).href;
    const allClients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of allClients) {
      if (client.url.startsWith(self.location.origin) && 'focus' in client) {
        await client.navigate(target);
        return client.focus();
      }
    }
    return self.clients.openWindow(target);
  })());
});

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);
  if (url.origin !== self.location.origin) return;
  if (event.request.method !== 'GET') return;

  const privatePath = url.pathname.startsWith('/api/')
    || url.pathname.startsWith('/panel')
    || url.pathname.startsWith('/manage')
    || url.pathname.startsWith('/invite');
  if (privatePath) return;

  const isStatic = url.pathname.startsWith('/_next/static/')
    || CACHEABLE_STATIC_PREFIXES.some((prefix) => url.pathname.startsWith(prefix));
  if (!isStatic) return;

  event.respondWith(fetch(event.request));
});
