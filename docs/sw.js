// Stores the whole app on the phone so it opens in airplane mode. Change VERSION with every release.
const VERSION = "2";   // keep the same as VERSION in app.js
const CACHE = `flight-gps-log-${VERSION}`;
const FILES = ["./", "style.css", "app.js", "record.js", "store.js", "manifest.webmanifest", "icon-180.png", "icon-512.png"];

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(CACHE)
    .then((cache) => Promise.all(FILES.map(async (file) => {
      // The query keeps a CDN from answering with files of the previous version.
      const response = await fetch(`${file}?v=${VERSION}`, { cache: "reload" });
      if (!response.ok) throw new Error(`${file}: ${response.status}`);
      await cache.put(file, response);
    })))
    .then(() => self.skipWaiting()));
});

self.addEventListener("activate", (event) => {
  event.waitUntil(caches.keys()
    .then((keys) => Promise.all(keys.filter((key) => key.startsWith("flight-gps-log-") && key !== CACHE)
      .map((key) => caches.delete(key))))
    .then(() => self.clients.claim()));
});

self.addEventListener("fetch", (event) => {
  if (event.request.method !== "GET") return;
  event.respondWith(caches.open(CACHE)
    .then((cache) => cache.match(event.request, { ignoreSearch: true }))
    .then((stored) => stored ?? fetch(event.request)));
});
