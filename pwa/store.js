// Historique local des messages reçus, dans IndexedDB : le service worker écrit, la page lit.
(function (root) {
  'use strict';

  var DB_NAME = 'totem';
  var STORE = 'messages';
  var LIMIT = 30;

  function open() {
    return new Promise(function (resolve, reject) {
      var request = root.indexedDB.open(DB_NAME, 1);
      request.onupgradeneeded = function () {
        request.result.createObjectStore(STORE, { keyPath: 'id' });
      };
      request.onsuccess = function () {
        resolve(request.result);
      };
      request.onerror = function () {
        reject(request.error);
      };
    });
  }

  function run(mode, work) {
    return open().then(function (db) {
      return new Promise(function (resolve, reject) {
        var transaction = db.transaction(STORE, mode);
        var result = work(transaction.objectStore(STORE));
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

  root.TotemStore = { all: all, get: get, add: add, clear: clear };
})(self);
