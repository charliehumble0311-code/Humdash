/* HumDash offline support. The game page is fetched fresh when online, skipping the phone's HTTP cache, (so updates arrive straight away)
   and served from the cache when offline. Online scores and saves (Supabase) are never cached. */
const V='hd-5fce2eb301',CORE=['./','index.html','manifest.webmanifest?v=0f7f01e5','icons/icon-192.png?v=0f7f01e5','icons/icon-512.png?v=0f7f01e5','icons/icon-maskable-512.png?v=0f7f01e5','icons/apple-touch-icon.png?v=0f7f01e5','icons/favicon.png?v=0f7f01e5','chars/bear.png','chars/cow.png','chars/fox.png','chars/lion.png','chars/penguin.png','chars/turtle.png','chars/wolf.png'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(V).then(c=>c.addAll(CORE)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==V).map(k=>caches.delete(k)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const r=e.request,u=new URL(r.url);
  if(r.method!=='GET'||u.origin!==location.origin)return;
  if(r.mode==='navigate'||u.pathname.endsWith('/index.html')){
    e.respondWith(fetch(r.url,{cache:'no-store',credentials:'same-origin'}).then(res=>{const cp=res.clone();caches.open(V).then(c=>c.put('index.html',cp));return res}).catch(()=>caches.match('index.html')));return}
  e.respondWith(caches.match(r).then(hit=>hit||fetch(r).then(res=>{const cp=res.clone();caches.open(V).then(c=>c.put(r,cp));return res})));
});
