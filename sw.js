const CACHE_NAME='lammetna-shell-v24.0.0';
const CORE=['./','./index.html','./manifest.webmanifest','./icon.svg','./version.json'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(CACHE_NAME).then(c=>c.addAll(CORE)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('lammetna-shell-')&&k!==CACHE_NAME).map(k=>caches.delete(k)))).then(()=>self.clients.claim()))});
self.addEventListener('message',e=>{if(e.data?.type==='SKIP_WAITING')self.skipWaiting()});
self.addEventListener('fetch',e=>{const q=e.request,u=new URL(q.url);if(q.method!=='GET'||u.origin!==self.location.origin)return;if(q.mode==='navigate'||u.pathname.endsWith('/version.json')||u.pathname.endsWith('/index.html')){e.respondWith(fetch(q,{cache:'no-store'}).then(r=>{if(r.ok&&q.mode==='navigate')caches.open(CACHE_NAME).then(c=>c.put('./index.html',r.clone()));return r}).catch(()=>caches.match(q).then(x=>x||caches.match('./index.html'))));return}e.respondWith(caches.match(q).then(hit=>hit||fetch(q).then(r=>{if(r.ok)caches.open(CACHE_NAME).then(c=>c.put(q,r.clone()));return r}))) });
