// Service worker "rede primeiro": pega a versão nova se tiver internet, senão usa o cache.
const CACHE = 'monstrometro-v11';
const ARQUIVOS = ['./', 'index.html', 'config.js', 'manifest.webmanifest', 'icon.svg', 'icon-192.png', 'icon-512.png',
  'latas/absolutely-zero.webp', 'latas/dragon-lemon.webp', 'latas/dragon-peach.webp', 'latas/fiesta-mango.webp', 'latas/khaotic.webp', 'latas/mango-loco.webp', 'latas/original.webp', 'latas/pacific-punch.webp', 'latas/paradise.webp', 'latas/pipeline-punch.webp', 'latas/strawberry.webp', 'latas/ultra.webp', 'latas/violet.webp', 'latas/watermelon.webp'];

self.addEventListener('install', (e) => {
  // um por um: se faltar o config.js, o resto ainda é guardado
  e.waitUntil(caches.open(CACHE).then((c) => Promise.allSettled(ARQUIVOS.map((a) => c.add(a)))));
  self.skipWaiting();
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((ks) =>
    Promise.all(ks.filter((k) => k.startsWith('monstrometro') && k !== CACHE).map((k) => caches.delete(k)))));
  self.clients.claim();
});
self.addEventListener('fetch', (e) => {
  // Supabase e CDN (outra origem) passam direto: preço velho em cache enganaria
  if (e.request.method !== 'GET' || new URL(e.request.url).origin !== location.origin) return;
  e.respondWith(fetch(e.request).then((r) => {
    if (r.ok) { const copia = r.clone(); caches.open(CACHE).then((c) => c.put(e.request, copia)); }
    return r;
  }).catch(() => caches.match(e.request)));
});
