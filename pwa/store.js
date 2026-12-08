// Historique local des messages reçus et dernière liste de raccourcis, dans IndexedDB : le service worker
// écrit, la page lit.
(function (root) {
  'use strict';

  var DB_NAME = 'totem';
  var STORE = 'messages';
  var META = 'meta';
  var SHORTCUTS_KEY = 'shortcuts';
  var LIMIT = 30;

  function open() {
    return new Promise(function (resolve, reject) {
      var request = root.indexedDB.open(DB_NAME, 2);
      request.onupgradeneeded = function () {
        var db = request.result;
        if (!db.objectStoreNames.contains(STORE)) db.createObjectStore(STORE, { keyPath: 'id' });
        if (!db.objectStoreNames.contains(META)) db.createObjectStore(META, { keyPath: 'key' });
      };
      request.onsuccess = function () {
        resolve(request.result);
      };
      request.onerror = function () {
        reject(request.error);
      };
    });
  }

  function run(mode, work, storeName) {
    var name = storeName || STORE;
    return open().then(function (db) {
      return new Promise(function (resolve, reject) {
        var transaction = db.transaction(name, mode);
        var result = work(transaction.objectStore(name));
        transaction.oncomplete = function () {
          db.close();
          resolve(result && 'result' in result ? result.result : undefined);
        };
        transaction.onerror = function () {
          db.close();
          reject(transaction.error);
        };
      });
    });
  }

  function all() {
    return run('readonly', function (store) {
      return store.getAll();
    }).then(function (messages) {
      return (messages || []).sort(function (a, b) {
        return b.receivedAt - a.receivedAt;
      });
    });
  }

  function get(id) {
    return run('readonly', function (store) {
      return store.get(id);
    });
  }

  function add(message) {
    return run('readwrite', function (store) {
      store.put(message);
    })
      .then(all)
      .then(function (messages) {
        var extra = messages.slice(LIMIT);
        if (!extra.length) return undefined;
        return run('readwrite', function (store) {
          extra.forEach(function (old) {
            store.delete(old.id);
          });
        });
      });
  }

  function clear() {
    return run('readwrite', function (store) {
      store.clear();
    });
  }

  // Remplace la liste entière : l'iPad envoie toujours la liste complète.
  function setShortcuts(items, receivedAt) {
    return run(
      'readwrite',
      function (store) {
        store.put({ key: SHORTCUTS_KEY, items: items, receivedAt: receivedAt });
      },
      META
    );
  }

  function shortcuts() {
    return run(
      'readonly',
      function (store) {
        return store.get(SHORTCUTS_KEY);
      },
      META
    );
  }

  root.TotemStore = { all: all, get: get, add: add, clear: clear, setShortcuts: setShortcuts, shortcuts: shortcuts };
})(self);
