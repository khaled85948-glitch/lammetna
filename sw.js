const CACHE_NAME = 'lammetna-v77.0';
const CORE = ['./', './index.html', './version.json'];
self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE_NAME).then(cache => cache.addAll(CORE)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(
    keys.filter(key => key.startsWith('lammetna-') && key !== CACHE_NAME).map(key => caches.delete(key))
  )).then(() => self.clients.claim()));
});
self.addEventListener('message', event => {
  if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting();
});
self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const requestUrl = req.url;
  const originPrefix = self.location.origin + '/';
  if (requestUrl !== self.location.origin && !requestUrl.startsWith(originPrefix)) return;
  const path = requestUrl.split('?')[0].split('#')[0];
  const isShell = path.endsWith('/index.html') || path.endsWith('/version.json') || path.endsWith('/sw.js') || path.endsWith('/');
  if (isShell) {
    event.respondWith(fetch(req, { cache: 'no-store' }).then(response => {
      if (response && response.ok) caches.open(CACHE_NAME).then(cache => cache.put(req, response.clone()));
      return response;
    }).catch(() => caches.match(req).then(hit => hit || caches.match('./index.html'))));
    return;
  }
  event.respondWith(fetch(req).then(response => {
    if (response && response.ok) caches.open(CACHE_NAME).then(cache => cache.put(req, response.clone()));
    return response;
  }).catch(() => caches.match(req)));
});
