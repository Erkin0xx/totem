// Page de la PWA Totem : appairage pas à pas, raccourcis à ajouter, messages reçus, bouton « Éteindre ».
(function () {
  'use strict';

  var L = self.TotemLib;
  var S = self.TotemStore;
  var KEY_STORAGE = 'totem.serverKey';
  var SUPABASE_STORAGE = 'totem.supabase';

  var registration = null;
  var subscription = null;
  var editingKey = false;

  function $(id) {
    return document.getElementById(id);
  }

  function setText(id, value, tone) {
    var element = $(id);
    element.textContent = value || '';
    element.classList.remove('ok', 'warn', 'error');
    if (tone) element.classList.add(tone);
  }

  function isStandalone() {
    return window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  }

  function isAppleMobile() {
    return /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }

  // Sur iPhone, Web Push n'existe que dans l'app ajoutée à l'écran d'accueil.
  function canSubscribeHere() {
    return !isAppleMobile() || isStandalone();
  }

  function pushSupported() {
    return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  }

  function storedKey() {
    try {
      var key = localStorage.getItem(KEY_STORAGE);
      return L.isServerKey(key) ? key : null;
    } catch (error) {
      return null;
    }
  }

  function saveKey(key) {
    try {
      localStorage.setItem(KEY_STORAGE, key);
    } catch (error) {
      setText('setup-status', 'Stockage indisponible : la clé ne sera pas gardée.', 'error');
    }
  }

  function supabaseConfig() {
    try {
      var saved = JSON.parse(localStorage.getItem(SUPABASE_STORAGE) || 'null');
      return saved ? L.validateSupabase(saved).config : null;
    } catch (error) {
      return null;
    }
  }

  function copy(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }
    return Promise.reject(new Error('Presse-papiers indisponible.'));
  }

  function formatDate(timestamp) {
    return new Intl.DateTimeFormat('fr-FR', {
      weekday: 'short',
      day: 'numeric',
      month: 'short',
      hour: '2-digit',
      minute: '2-digit',
    }).format(new Date(timestamp));
  }

  // MARK: Étapes d'appairage

  function render() {
    var key = storedKey();
    var standalone = isStandalone();
    var subscribed = !!subscription && (!key || subscriptionMatches(key));

    var install = $('step-install');
    install.classList.toggle('done', standalone || !isAppleMobile());
    if (standalone) {
      setText('install-state', 'Totem est ouvert depuis l’écran d’accueil.', 'ok');
    } else if (isAppleMobile()) {
      setText('install-state', 'Totem est ouvert dans Safari.', 'warn');
    } else {
      setText('install-state', 'Navigateur de bureau : l’écran d’accueil n’est pas nécessaire.', 'ok');
    }
    $('install-help').hidden = standalone || !isAppleMobile();

    $('step-key').classList.toggle('done', !!key && !editingKey);
    $('key-known').hidden = !key || editingKey;
    $('key-form').hidden = !!key && !editingKey;
    if (key) {
      setText('key-state', 'Clé reçue (' + key.slice(0, 8) + '…).', 'ok');
    } else {
      setText('key-state', 'Aucune clé : scanne le QR code de l’iPad, ou colle sa clé ici.', 'warn');
    }
    if (key && !standalone && isAppleMobile()) {
      setText('key-state', 'Clé reçue. Si l’app de l’écran d’accueil ne la retrouve pas, copie-la maintenant pour la recoller là-bas.', 'ok');
    }

    var enable = $('enable');
    var ready = !!key && canSubscribeHere() && pushSupported();
    $('step-enable').classList.toggle('done', subscribed);
    $('step-enable').classList.toggle('blocked', !ready);
    enable.disabled = !ready;
    enable.textContent = subscribed ? 'Réactiver les notifications' : 'Activer les notifications';
    if (!pushSupported()) {
      setText('enable-state', canSubscribeHere() ? 'Ce navigateur ne gère pas Web Push.' : 'Ouvre Totem depuis l’écran d’accueil.', 'warn');
    } else if (!canSubscribeHere()) {
      setText('enable-state', 'Ouvre Totem depuis l’écran d’accueil pour activer les notifications.', 'warn');
    } else if (subscribed) {
      setText('enable-state', 'Notifications actives sur cet appareil.', 'ok');
    } else if (Notification.permission === 'denied') {
      setText('enable-state', 'Notifications refusées : Réglages de l’iPhone, Notifications, Totem.', 'warn');
    } else {
      setText('enable-state', key ? 'Touche le bouton, puis autorise.' : 'Il faut d’abord la clé de l’iPad.', null);
    }

    var text = null;
    if (subscribed && key) {
      try {
        text = L.pairingText(subscription, key);
      } catch (error) {
        setText('setup-status', error.message, 'error');
      }
    }
    $('step-pair').classList.toggle('blocked', !text);
    $('pair-text').hidden = !text;
    $('pair-copy').hidden = !text;
    $('pair-text').value = text || '';
  }

  function subscriptionMatches(key) {
    var options = subscription && subscription.options;
    // Safari ancien : pas d'options, on suppose la clé enregistrée au moment de l'abonnement.
    if (!options || !options.applicationServerKey) return true;
    return L.sameKey(options.applicationServerKey, key);
  }

  async function enableNotifications() {
    setText('setup-status', '');
    var key = storedKey();
    if (!key) return;
    // Première attente du geste : iOS n'accepte la demande d'autorisation que pendant un toucher.
    var permission = await Notification.requestPermission();
    if (permission !== 'granted') {
      setText('setup-status', 'Autorisation refusée : Réglages de l’iPhone, Notifications, Totem.', 'error');
      render();
      return;
    }
    try {
      var reg = registration || (await navigator.serviceWorker.ready);
      var current = await reg.pushManager.getSubscription();
      if (current && current.options && current.options.applicationServerKey && !L.sameKey(current.options.applicationServerKey, key)) {
        await current.unsubscribe();
        current = null;
      }
      subscription = current || (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: L.base64UrlToBytes(key) }));
      setText('setup-status', 'Notifications activées. Copie maintenant le texte d’appairage.', 'ok');
    } catch (error) {
      setText('setup-status', 'Abonnement impossible : ' + error.message, 'error');
    }
    render();
  }

  function saveKeyFromInput(event) {
    event.preventDefault();
    var key = L.extractServerKey($('key-input').value);
    if (!key) {
      setText('setup-status', 'Clé illisible : colle la clé entière ou le lien de l’iPad.', 'error');
      return;
    }
    var changed = key !== storedKey();
    saveKey(key);
    editingKey = false;
    $('key-input').value = '';
    setText('setup-status', changed && subscription ? 'Nouvelle clé : réactive les notifications puis recopie le texte.' : 'Clé enregistrée.', 'ok');
    render();
  }

  // MARK: Raccourcis

  // Relit la liste au rendu : seul un lien de partage iCloud devient un bouton, même depuis le stockage.
  function fillShortcuts(list, items, statusId) {
    var shortcuts = L.normalizeShortcuts(items) || [];
    list.replaceChildren();
    shortcuts.forEach(function (shortcut) {
      var item = document.createElement('li');
      var label = document.createElement('div');
      var name = document.createElement('strong');
      name.textContent = shortcut.name;
      label.append(name);
      if (shortcut.description) {
        var description = document.createElement('span');
        description.textContent = shortcut.description;
        label.append(description);
      }
      var buttons = document.createElement('div');
      buttons.className = 'row';
      var add = link('Ajouter le raccourci', shortcut.url, '');
      // Une PWA installée ouvre un lien externe dans une vue Safari intégrée, pas dans Safari
      // (https://firt.dev/ios-12.2/) : _blank garde seulement l'état de la page derrière elle.
      add.target = '_blank';
      add.setAttribute('aria-label', 'Ajouter le raccourci ' + shortcut.name);
      // Secours si la vue intégrée ne passe pas la main à Raccourcis : coller le lien dans Safari.
      var copyButton = document.createElement('button');
      copyButton.type = 'button';
      copyButton.className = 'secondary';
      copyButton.textContent = 'Copier le lien';
      copyButton.setAttribute('aria-label', 'Copier le lien du raccourci ' + shortcut.name);
      copyButton.addEventListener('click', function () {
        copy(shortcut.url).then(
          function () {
            setText(statusId, 'Lien copié : colle-le dans Safari pour ouvrir « ' + shortcut.name + ' ».', 'ok');
          },
          function () {
            setText(statusId, 'Copie impossible : ' + shortcut.url, 'error');
          }
        );
      });
      buttons.append(add, copyButton);
      item.append(label, buttons);
      list.append(item);
    });
    return shortcuts.length;
  }

  async function renderShortcuts() {
    var saved = null;
    try {
      saved = await S.shortcuts();
    } catch (error) {
      saved = null;
    }
    var count = fillShortcuts($('shortcuts'), saved && saved.items, 'shortcuts-status');
    $('shortcuts-empty').hidden = count > 0;
    $('shortcuts-help').hidden = count === 0;
  }

  // MARK: Messages

  async function renderHistory() {
    var list = $('history');
    var messages = [];
    try {
      messages = await S.all();
    } catch (error) {
      messages = [];
    }
    list.replaceChildren();
    messages.forEach(function (message) {
      var item = document.createElement('li');
      var button = document.createElement('button');
      button.type = 'button';
      var title = document.createElement('strong');
      title.textContent = message.title;
      var detail = document.createElement('span');
      detail.textContent = formatDate(message.receivedAt) + ' · ' + (message.body || '').split('\n')[0];
      button.append(title, detail);
      button.addEventListener('click', function () {
        openMessage(message.id);
      });
      item.append(button);
      list.append(item);
    });
    $('history-empty').hidden = messages.length > 0;
  }

  async function showMessage(id) {
    var message = null;
    try {
      message = await S.get(id);
    } catch (error) {
      message = null;
    }
    if (!message) {
      closeMessage();
      setText('setup-status', 'Message introuvable dans l’historique de cet iPhone.', 'error');
      return;
    }
    $('home').hidden = true;
    $('message-view').hidden = false;
    setText('message-date', 'Reçu ' + formatDate(message.receivedAt));
    setText('message-title', message.title);
    setText('message-body', message.body);
    setText('message-status', '');

    var actions = $('message-actions');
    actions.replaceChildren();
    if (message.url) actions.append(link('Ouvrir', message.url, 'secondary'));
    $('message-shortcuts').hidden = fillShortcuts($('message-shortcuts'), message.shortcuts, 'message-status') === 0;
    (message.actions || []).forEach(function (action) {
      var config = supabaseConfig();
      if (action.kind === 'all-off' && config) {
        var button = document.createElement('button');
        button.type = 'button';
        button.className = 'danger';
        button.textContent = action.label;
        button.addEventListener('click', function () {
          allOff(config, action, button);
        });
        actions.append(button);
      } else {
        actions.append(link(action.label, action.url, action.kind === 'all-off' ? 'danger' : ''));
      }
    });
    window.scrollTo(0, 0);
  }

  // Passe par le fragment pour que le bouton Retour du navigateur ramène à l'accueil.
  function openMessage(id) {
    var hash = '#m=' + encodeURIComponent(id);
    if (location.hash === hash) {
      showMessage(id);
    } else {
      location.hash = hash;
    }
  }

  function link(label, url, tone) {
    var anchor = document.createElement('a');
    anchor.className = 'button' + (tone ? ' ' + tone : '');
    anchor.href = url;
    anchor.textContent = label;
    if (/^https:/.test(url)) anchor.rel = 'noopener noreferrer';
    return anchor;
  }

  async function allOff(config, action, button) {
    if (!window.confirm('Éteindre toute la maison ?')) return;
    button.disabled = true;
    setText('message-status', 'Envoi…');
    try {
      var request = L.allOffRequest(config);
      var response = await fetch(request.url, request.init);
      var result = L.allOffResult(response.status);
      setText('message-status', result.text, result.ok ? 'ok' : 'error');
      if (!result.ok) offerShortcut(action);
    } catch (error) {
      setText('message-status', 'Supabase injoignable. Le raccourci reste possible.', 'error');
      offerShortcut(action);
    }
    button.disabled = false;
  }

  function offerShortcut(action) {
    if (/^shortcuts:/.test(action.url) && !document.getElementById('shortcut-fallback')) {
      var fallback = link('Ouvrir le raccourci', action.url, 'secondary');
      fallback.id = 'shortcut-fallback';
      $('message-actions').append(fallback);
    }
  }

  function closeMessage() {
    $('message-view').hidden = true;
    $('home').hidden = false;
    if (L.messageIdFromFragment(location.hash)) {
      history.replaceState(null, '', location.pathname + location.search);
    }
  }

  function route() {
    var key = L.keyFromFragment(location.hash);
    if (key && key !== storedKey()) {
      saveKey(key);
      if (subscription) setText('setup-status', 'Nouvelle clé reçue : réactive les notifications puis recopie le texte.', 'warn');
    }
    var id = L.messageIdFromFragment(location.hash);
    if (id) {
      showMessage(id);
    } else {
      closeMessage();
    }
    render();
  }

  // MARK: Réglages Supabase

  function loadSupabaseForm() {
    var saved = null;
    try {
      saved = JSON.parse(localStorage.getItem(SUPABASE_STORAGE) || 'null');
    } catch (error) {
      saved = null;
    }
    $('supabase-url').value = (saved && saved.url) || '';
    $('supabase-key').value = (saved && saved.key) || '';
    $('supabase-token').value = (saved && saved.token) || '';
  }

  function saveSupabase(event) {
    event.preventDefault();
    var result = L.validateSupabase({
      url: $('supabase-url').value,
      key: $('supabase-key').value,
      token: $('supabase-token').value,
    });
    if (result.error) {
      setText('supabase-status', result.error, 'error');
      return;
    }
    try {
      if (result.config) {
        localStorage.setItem(SUPABASE_STORAGE, JSON.stringify(result.config));
        setText('supabase-status', 'Enregistré sur cet iPhone. « Éteindre » appellera Supabase.', 'ok');
      } else {
        localStorage.removeItem(SUPABASE_STORAGE);
        setText('supabase-status', 'Réglages vides : « Éteindre » ouvrira le raccourci.', 'ok');
      }
    } catch (error) {
      setText('supabase-status', 'Stockage indisponible.', 'error');
    }
    loadSupabaseForm();
  }

  function clearSupabase() {
    try {
      localStorage.removeItem(SUPABASE_STORAGE);
    } catch (error) {
      // Rien à effacer.
    }
    loadSupabaseForm();
    setText('supabase-status', 'Réglages effacés : « Éteindre » ouvrira le raccourci.', 'ok');
  }

  // MARK: Démarrage

  async function startServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    try {
      registration = await navigator.serviceWorker.register('sw.js');
      var ready = await navigator.serviceWorker.ready;
      registration = ready;
      if ('PushManager' in window) subscription = await ready.pushManager.getSubscription();
    } catch (error) {
      setText('setup-status', 'Service worker indisponible : ' + error.message, 'error');
    }
    render();
  }

  function bind() {
    $('enable').addEventListener('click', enableNotifications);
    $('key-form').addEventListener('submit', saveKeyFromInput);
    $('key-change').addEventListener('click', function () {
      editingKey = true;
      render();
    });
    $('key-copy').addEventListener('click', function () {
      copy(storedKey() || '').then(
        function () {
          setText('setup-status', 'Clé copiée.', 'ok');
        },
        function () {
          setText('setup-status', 'Copie impossible : recopie le lien de l’iPad.', 'error');
        }
      );
    });
    $('key-paste').addEventListener('click', function () {
      if (!navigator.clipboard || !navigator.clipboard.readText) {
        setText('setup-status', 'Colle la clé à la main dans le champ.', 'warn');
        return;
      }
      navigator.clipboard.readText().then(
        function (text) {
          $('key-input').value = text;
        },
        function () {
          setText('setup-status', 'Lecture du presse-papiers refusée : colle à la main.', 'warn');
        }
      );
    });
    $('pair-copy').addEventListener('click', function () {
      copy($('pair-text').value).then(
        function () {
          setText('setup-status', 'Texte copié. Colle-le dans Totem, Réglages, Notifications iPhone.', 'ok');
        },
        function () {
          $('pair-text').select();
          setText('setup-status', 'Copie impossible : sélectionne le texte et copie-le à la main.', 'error');
        }
      );
    });
    $('message-close').addEventListener('click', closeMessage);
    $('supabase-form').addEventListener('submit', saveSupabase);
    $('supabase-clear').addEventListener('click', clearSupabase);
    window.addEventListener('hashchange', route);
    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') {
        renderHistory();
        renderShortcuts();
      }
    });
    if ('serviceWorker' in navigator) {
      navigator.serviceWorker.addEventListener('message', function (event) {
        var data = event.data || {};
        if (data.type === 'open-message' && data.id) {
          openMessage(data.id);
          renderHistory();
        } else if (data.type === 'message-received') {
          renderHistory();
          renderShortcuts();
        }
      });
    }
  }

  bind();
  loadSupabaseForm();
  route();
  renderHistory();
  renderShortcuts();
  startServiceWorker();
})();
