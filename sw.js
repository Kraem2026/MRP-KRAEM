// Service Worker minimalista (Network-First) para instalabilidad PWA de KRAEM ERP
const SW_VERSION = 'kraem-erp-v1';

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
