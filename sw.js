// Service Worker (Network-First + Web Push VAPID) para PWA de KRAEM ERP
const SW_VERSION = 'kraem-erp-v2';

self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  if (url.origin !== self.location.origin) return;
  // Siempre red primero para reflejar cambios de GitHub Pages al instante
  event.respondWith(
    fetch(event.request).catch(() => caches.match(event.request))
  );
});

self.addEventListener('push', (event) => {
  let payload = {};
  try {
    payload = event.data ? event.data.json() : {};
  } catch (_) {
    try {
      payload = { body: event.data ? event.data.text() : '' };
    } catch (_) {
      payload = {};
    }
  }

  const title = payload.title || 'KRAEM ERP';
  const rawUrl = payload.url || './dashboard.html';
  const options = {
    body: payload.body || 'Tienes una actualización en el sistema.',
    icon: './icon-192.png',
    badge: './icon-192.png',
    vibrate: Array.isArray(payload.vibrate) ? payload.vibrate : [220, 100, 220],
    tag: payload.tag || ('kraem-push-' + Date.now()),
    renotify: true,
    requireInteraction: Boolean(payload.requireInteraction),
    data: { url: rawUrl }
  };

  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const rawUrl = (event.notification && event.notification.data && event.notification.data.url) || './dashboard.html';
  const cleanRel = String(rawUrl).replace(/^\.?\//, '');
  const resolvedUrl = new URL(cleanRel, self.registration.scope).href;

  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clientList) => {
      for (const c of clientList) {
        if (!c || !c.url || !c.url.startsWith(self.registration.scope)) continue;
        if ('focus' in c) c.focus();
        try {
          const curUrl = new URL(c.url);
          if (curUrl.pathname.toLowerCase().endsWith('/dashboard.html')) {
            c.postMessage({ type: 'KRAEM_OPEN_URL', url: cleanRel });
            return c;
          }
        } catch (_) {}
        if ('navigate' in c) return c.navigate(resolvedUrl);
        return c;
      }
      if (self.clients.openWindow) return self.clients.openWindow(resolvedUrl);
    })
  );
});
