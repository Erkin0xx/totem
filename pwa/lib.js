// Règles pures de la PWA, sans DOM : partagées par la page, le service worker et les tests node.
(function (root) {
  'use strict';

  var PAIRING_PREFIX = 'totem-push:v1:';
  var SAFE_SCHEMES = ['https:', 'shortcuts:'];
  var MAX_ACTIONS = 4;
  var MAX_SHORTCUTS = 12;

  function bytesToBase64Url(bytes) {
    var binary = '';
    var view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    for (var i = 0; i < view.length; i += 1) binary += String.fromCharCode(view[i]);
    return root.btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  function base64UrlToBytes(text) {
    if (typeof text !== 'string' || !/^[A-Za-z0-9_-]*={0,2}$/.test(text)) return null;
    var body = text.replace(/=+$/, '');
    if (body.length % 4 === 1) return null;
    var standard = body.replace(/-/g, '+').replace(/_/g, '/');
    standard += '===='.slice(0, (4 - (standard.length % 4)) % 4);
    try {
      var binary = root.atob(standard);
      var bytes = new Uint8Array(binary.length);
      for (var i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
      return bytes;
    } catch (error) {
      return null;
    }
  }

  // Clé publique VAPID de l'iPad : point P-256 non compressé, 65 octets commençant par 0x04.
  function isServerKey(text) {
    var bytes = base64UrlToBytes(text);
    return !!bytes && bytes.length === 65 && bytes[0] === 4;
  }

  function fragmentParams(hash) {
    return new root.URLSearchParams(String(hash || '').replace(/^#/, ''));
  }

  function keyFromFragment(hash) {
    var key = (fragmentParams(hash).get('k') || '').trim();
    return isServerKey(key) ? key : null;
  }

  function messageIdFromFragment(hash) {
    var id = (fragmentParams(hash).get('m') || '').trim();
    return /^[A-Za-z0-9_-]{1,64}$/.test(id) ? id : null;
  }

  // Accepte la clé seule ou le lien complet affiché par l'iPad.
  function extractServerKey(text) {
    var value = String(text || '').replace(/\s+/g, '');
    if (!value) return null;
    var hashIndex = value.indexOf('#');
    if (hashIndex >= 0) return keyFromFragment(value.slice(hashIndex));
    return isServerKey(value) ? value : null;
  }

  function sameKey(buffer, serverKey) {
    if (!buffer) return false;
    return bytesToBase64Url(new Uint8Array(buffer)) === serverKey;
  }

  // Texte d'appairage lu par Totem : préfixe versionné puis JSON de l'abonnement en base64url.
  function pairingText(subscription, serverKey) {
    var json = subscription && typeof subscription.toJSON === 'function' ? subscription.toJSON() : subscription;
    if (!json || typeof json.endpoint !== 'string' || !json.keys || !json.keys.p256dh || !json.keys.auth) {
      throw new Error('Abonnement incomplet.');
    }
    if (!/^https:\/\//.test(json.endpoint)) throw new Error('Adresse d’abonnement non sécurisée.');
    var content = { endpoint: json.endpoint, keys: { p256dh: json.keys.p256dh, auth: json.keys.auth } };
    if (serverKey) content.k = serverKey;
    return PAIRING_PREFIX + bytesToBase64Url(new root.TextEncoder().encode(JSON.stringify(content)));
  }

  // Les liens finissent en href : seuls https et shortcuts passent, jamais javascript: ni data:.
  function safeLink(value) {
    if (typeof value !== 'string' || !value) return null;
    try {
      var url = new root.URL(value);
      return SAFE_SCHEMES.indexOf(url.protocol) >= 0 ? url.href : null;
    } catch (error) {
      return null;
    }
  }

  function text(value, max) {
    return typeof value === 'string' ? value.slice(0, max) : '';
  }

  // Lien de partage iCloud de Raccourcis, seul lien admis dans la liste : il ouvre la page d'import d'Apple.
  // Même règle que ShortcutLinkRules sur l'iPad, forme canonique https://www.icloud.com/shortcuts/<id>.
  function shortcutLink(value) {
    if (typeof value !== 'string') return null;
    var url;
    try {
      url = new root.URL(value);
    } catch (error) {
      return null;
    }
    if (url.protocol !== 'https:' || url.username || url.password || url.port) return null;
    if (url.hostname !== 'www.icloud.com' && url.hostname !== 'icloud.com') return null;
    var match = /^\/shortcuts\/([A-Za-z0-9]{16,64})\/?$/i.exec(url.pathname);
    return match ? 'https://www.icloud.com/shortcuts/' + match[1] : null;
  }

  // Liste de raccourcis envoyée par l'iPad ; null si le champ manque (message ordinaire).
  function normalizeShortcuts(raw) {
    if (!Array.isArray(raw)) return null;
    return raw
      .map(function (item) {
        if (!item || typeof item !== 'object') return null;
        var name = text(item.name, 80).trim();
        var url = shortcutLink(item.url);
        if (!name || !url) return null;
        return { name: name, url: url, description: text(item.description, 200).trim() };
      })
      .filter(Boolean)
      .slice(0, MAX_SHORTCUTS);
  }

  // Une liste vide envoyée exprès retire les raccourcis ; une liste dont rien n'a survécu au filtre est
  // ignorée (null), pour ne pas effacer la liste enregistrée.
  function payloadShortcuts(raw) {
    var list = normalizeShortcuts(raw);
    if (list && list.length === 0 && raw.length > 0) return null;
    return list;
  }

  // Charge utile de Totem (title, body, url, tag, actions, shortcuts) ; tout ce qui manque ou déroute est écarté.
  function normalizePayload(raw) {
    var data = raw;
    if (typeof raw === 'string') {
      try {
        data = JSON.parse(raw);
      } catch (error) {
        return { title: 'Totem', body: raw.slice(0, 4000), url: null, tag: '', actions: [], shortcuts: null };
      }
    }
    if (!data || typeof data !== 'object') data = {};
    var actions = Array.isArray(data.actions) ? data.actions : [];
    return {
      title: text(data.title, 200).trim() || 'Totem',
      body: text(data.body, 4000),
      url: safeLink(data.url),
      tag: /^[A-Za-z0-9_-]{1,64}$/.test(data.tag || '') ? data.tag : '',
      actions: actions
        .map(function (action) {
          if (!action || typeof action !== 'object') return null;
          var label = text(action.label, 60).trim();
          var url = safeLink(action.url);
          if (!label || !url) return null;
          return { label: label, url: url, kind: action.kind === 'all-off' ? 'all-off' : null };
        })
        .filter(Boolean)
        .slice(0, MAX_ACTIONS),
      shortcuts: payloadShortcuts(data.shortcuts),
    };
  }

  // Réglages Supabase facultatifs : les trois valeurs ou aucune.
  function validateSupabase(input) {
    var url = String((input && input.url) || '').trim().replace(/\/+$/, '');
    var key = String((input && input.key) || '').trim();
    var token = String((input && input.token) || '').trim();
    if (!url && !key && !token) return { config: null, error: null };
    if (!url || !key || !token) return { config: null, error: 'Renseigne les trois champs, ou aucun.' };
    var parsed;
    try {
      parsed = new root.URL(url);
    } catch (error) {
      parsed = null;
    }
    // Même règle que la CSP (connect-src https://*.supabase.co) : un domaine personnalisé serait bloqué.
    if (
      !parsed ||
      parsed.protocol !== 'https:' ||
      !/^[a-z0-9]+\.supabase\.co$/.test(parsed.hostname) ||
      parsed.port ||
      parsed.username ||
      parsed.password ||
      parsed.pathname !== '/' ||
      parsed.search ||
      parsed.hash
    ) {
      return { config: null, error: 'Adresse du projet attendue sous la forme https://<projet>.supabase.co.' };
    }
    if (!isPublicKey(key)) {
      return {
        config: null,
        error: 'Clé refusée : seule la clé publishable (sb_publishable_...) ou l\u2019ancienne clé anon est acceptée.',
      };
    }
    return { config: { url: parsed.origin, key: key, token: token }, error: null };
  }

  // Clé publique par nature : publishable, ou ancien JWT dont le rôle est anon. Tout le reste,
  // clé secrète ou service_role, contournerait la sécurité de la base et reste refusé.
  function isPublicKey(key) {
    if (/^sb_publishable_[A-Za-z0-9_-]+$/.test(key)) return true;
    var parts = key.split('.');
    if (parts.length !== 3) return false;
    var bytes = base64UrlToBytes(parts[1]);
    if (!bytes) return false;
    try {
      var claims = JSON.parse(new root.TextDecoder().decode(bytes));
      return !!claims && claims.role === 'anon';
    } catch (error) {
      return false;
    }
  }

  function allOffRequest(config) {
    return {
      url: config.url + '/rest/v1/rpc/request_all_off',
      init: {
        method: 'POST',
        headers: { apikey: config.key, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_token: config.token }),
        cache: 'no-store',
        credentials: 'omit',
        referrerPolicy: 'no-referrer',
      },
    };
  }

  function allOffResult(status) {
    if (status >= 200 && status < 300) return { ok: true, text: 'Demande envoyée : Totem éteint la maison.' };
    if (status === 401 || status === 403) {
      return { ok: false, text: 'Jeton refusé : vérifie le jeton dans les réglages de la PWA.' };
    }
    return { ok: false, text: 'Supabase a répondu ' + status + '.' };
  }

  root.TotemLib = {
    PAIRING_PREFIX: PAIRING_PREFIX,
    bytesToBase64Url: bytesToBase64Url,
    base64UrlToBytes: base64UrlToBytes,
    isServerKey: isServerKey,
    keyFromFragment: keyFromFragment,
    messageIdFromFragment: messageIdFromFragment,
    extractServerKey: extractServerKey,
    sameKey: sameKey,
    pairingText: pairingText,
    safeLink: safeLink,
    normalizePayload: normalizePayload,
    shortcutLink: shortcutLink,
    normalizeShortcuts: normalizeShortcuts,
    validateSupabase: validateSupabase,
    isPublicKey: isPublicKey,
    allOffRequest: allOffRequest,
    allOffResult: allOffResult,
  };
})(typeof self !== 'undefined' ? self : globalThis);
