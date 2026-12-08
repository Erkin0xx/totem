// Service worker de la PWA Totem : affiche les messages Web Push et ouvre la PWA sur le message touché.
importScripts('lib.js', 'store.js');

var CACHE = 'totem-v3';
var SHELL = [
  './',
  'index.html',
  'style.css',
  'lib.js',
  'store.js',
  'app.js',
  'manifest.webmanifest',
  'icons/icon-192.png',
  'icons/apple-touch-icon.png',
];

self.addEventListener('install', function (event) {
  event.waitUntil(
    caches
      .open(CACHE)
      .then(function (cache) {
        return cache.addAll(SHELL);
      })
      .then(function () {
        return self.skipWaiting();
      })
  );
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    caches
      .keys()
      .then(function (names) {
        return Promise.all(
          names
            .filter(function (name) {
              return name !== CACHE;
            })
            .map(function (name) {
              return caches.delete(name);
            })
        );
      })
      .then(function () {
        return self.clients.claim();
      })
  );
});

// Réseau d'abord pour recevoir les mises à jour publiées, cache en secours hors ligne.
self.addEventListener('fetch', function (event) {
  var request = event.request;
  if (request.method !== 'GET' || new URL(request.url).origin !== self.location.origin) return;
  event.respondWith(
    fetch(request)
      .then(function (response) {
        if (response.ok) {
          var copy = response.clone();
          caches.open(CACHE).then(function (cache) {
            cache.put(request, copy);
          });
        }
        return response;
      })
      .catch(function () {
        return caches.match(request, { ignoreSearch: true }).then(function (cached) {
          return cached || caches.match('./');
        });
      })
  );
});

function newId() {
  if (self.crypto && typeof self.crypto.randomUUID === 'function') return self.crypto.randomUUID();
  return String(Date.now()) + '-' + Math.random().toString(36).slice(2);
}

// iOS retire l'abonnement si un push n'affiche rien : la notification part même si le message est illisible.
self.addEventListener('push', function (event) {
  event.waitUntil(
    (async function () {
      var raw = null;
      try {
        raw = event.data ? event.data.text() : null;
      } catch (error) {
        raw = null;
      }
      var message = TotemLib.normalizePayload(raw);
      var record = Object.assign({ id: newId(), receivedAt: Date.now() }, message);
      var options = { body: message.body, data: { id: record.id }, icon: 'icons/icon-192.png' };
      if (message.tag) {
        options.tag = message.tag;
        options.renotify = true;
      }
      // La notification d'abord : un historique en panne ne doit pas la retarder ni l'empêcher.
      await self.registration.showNotification(message.title, options);
      try {
        await TotemStore.add(record);
      } catch (error) {
        // L'historique est un confort.
      }
      if (message.shortcuts) {
        try {
          await TotemStore.setShortcuts(message.shortcuts, record.receivedAt);
        } catch (error) {
          // La liste reste lisible dans le message lui-même.
        }
      }
      var windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      windows.forEach(function (client) {
        client.postMessage({ type: 'message-received', id: record.id });
      });
    })()
  );
});

self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  var id = event.notification.data && event.notification.data.id;
  var target = new URL(id ? './#m=' + encodeURIComponent(id) : './', self.registration.scope).href;
  event.waitUntil(
    (async function () {
      var windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      for (var i = 0; i < windows.length; i += 1) {
        try {
          windows[i].postMessage({ type: 'open-message', id: id });
          await windows[i].focus();
          return;
        } catch (error) {
          // Fenêtre inutilisable : on en ouvre une neuve.
        }
      }
      await self.clients.openWindow(target);
    })()
  );
});
