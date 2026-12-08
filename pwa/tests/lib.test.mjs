// Tests sans dépendance des règles pures de la PWA : node --test pwa/tests/*.test.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../lib.js', import.meta.url), 'utf8');
const context = vm.createContext({ btoa, atob, TextEncoder, TextDecoder, URL, URLSearchParams });
vm.runInContext(source, context, { filename: 'lib.js' });
const L = context.TotemLib;

// Clés de l'annexe A de la RFC 8291 : de vrais points P-256.
const serverKey = 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8';
const p256dh = 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4';
const auth = 'BTBZMqHH6r4Tts7J_aSIgg';
const endpoint = 'https://web.push.apple.com/QGuQyavXutnMIcsdTfP6TJ';

// Le même texte est relu par le test Swift PushPairingTests.parsesTheTextOfThePWAScript.
const expectedPairing =
  'totem-push:v1:eyJlbmRwb2ludCI6Imh0dHBzOi8vd2ViLnB1c2guYXBwbGUuY29tL1FHdVF5YXZYdXRuTUljc2RUZlA2VEoiLCJrZXlzIjp7InAyNTZkaCI6IkJDVnhzcjdOX2VOZ1ZScXZIdEQwelRac0VjNi1WVi1KdkxleGhxVXpPUmN4YU96aTYtQVlXWHZUQkhtNGJqeVBqczdWZDhwWkdINlNScGtOdG9JQWl3NCIsImF1dGgiOiJCVEJaTXFISDZyNFR0czdKX2FTSWdnIn0sImsiOiJCUDR6OUtzTjZuR1JUYlZZSV9jN1ZKU1BRVEJ0a2djeTI3bWxtbE1vWklJZ0RsbDZlM3ZDWUxvY0lubVlXQW1TNlRsekFDOHdFcUtLNlBCcnUzamw3QTgifQ';

test('base64url aller-retour et refus des caractères étrangers', () => {
  const bytes = new Uint8Array([0xfb, 0xff, 0xfe, 0x00, 0x3e]);
  assert.equal(L.bytesToBase64Url(bytes), '-__-AD4');
  assert.deepEqual(Array.from(L.base64UrlToBytes('-__-AD4')), Array.from(bytes));
  assert.equal(L.base64UrlToBytes('+//+AD4'), null);
  assert.equal(L.base64UrlToBytes('abcde'), null);
  assert.equal(L.base64UrlToBytes(42), null);
});

test('la clé de l’iPad se lit dans le fragment', () => {
  assert.equal(L.keyFromFragment('#k=' + serverKey), serverKey);
  assert.equal(L.keyFromFragment('#m=abc&k=' + serverKey), serverKey);
  assert.equal(L.keyFromFragment('k=' + serverKey), serverKey);
  assert.equal(L.keyFromFragment('#k=' + p256dh.slice(0, 40)), null);
  assert.equal(L.keyFromFragment('#k=' + auth), null);
  assert.equal(L.keyFromFragment(''), null);
  assert.equal(L.keyFromFragment(undefined), null);
});

test('identifiant de message dans le fragment', () => {
  assert.equal(L.messageIdFromFragment('#m=6f1c-22'), '6f1c-22');
  assert.equal(L.messageIdFromFragment('#m=<script>'), null);
  assert.equal(L.messageIdFromFragment('#k=' + serverKey), null);
});

test('clé collée seule, dans le lien complet, ou illisible', () => {
  assert.equal(L.extractServerKey(' ' + serverKey + '\n'), serverKey);
  assert.equal(L.extractServerKey('https://erkin0xx.github.io/totem/#k=' + serverKey), serverKey);
  assert.equal(L.extractServerKey('https://erkin0xx.github.io/totem/'), null);
  assert.equal(L.extractServerKey('bonjour'), null);
  assert.equal(L.extractServerKey(''), null);
});

test('le texte d’appairage suit le format lu par Totem', () => {
  const subscription = { endpoint, expirationTime: null, keys: { p256dh, auth } };
  const text = L.pairingText(subscription, serverKey);
  assert.equal(text, expectedPairing);
  assert.ok(text.startsWith('totem-push:v1:'));
  const json = JSON.parse(Buffer.from(text.slice('totem-push:v1:'.length), 'base64url').toString('utf8'));
  assert.deepEqual(json, { endpoint, keys: { p256dh, auth }, k: serverKey });
  // Un vrai PushSubscription passe par toJSON().
  assert.equal(L.pairingText({ toJSON: () => subscription }, serverKey), expectedPairing);
});

test('un abonnement incomplet ou en http est refusé', () => {
  assert.throws(() => L.pairingText({ endpoint, keys: { p256dh } }, serverKey));
  assert.throws(() => L.pairingText({ keys: { p256dh, auth } }, serverKey));
  assert.throws(() => L.pairingText({ endpoint: 'http://push.example.net/a', keys: { p256dh, auth } }, serverKey));
  assert.throws(() => L.pairingText(null, serverKey));
});

test('la charge utile de Totem est relue telle quelle', () => {
  const payload = JSON.stringify({
    title: 'Lampes oubliées',
    body: '1 lampe est restée allumée.\nSalon : Lampadaire',
    tag: 'lampes-oubliees',
    actions: [{ label: 'Éteindre', url: 'shortcuts://run-shortcut?name=Totem%20%C3%89teindre', kind: 'all-off' }],
  });
  const message = L.normalizePayload(payload);
  assert.equal(message.title, 'Lampes oubliées');
  assert.equal(message.body, '1 lampe est restée allumée.\nSalon : Lampadaire');
  assert.equal(message.tag, 'lampes-oubliees');
  assert.equal(message.url, null);
  assert.equal(message.actions.length, 1);
  assert.equal(message.actions[0].label, 'Éteindre');
  assert.equal(message.actions[0].url, 'shortcuts://run-shortcut?name=Totem%20%C3%89teindre');
  assert.equal(message.actions[0].kind, 'all-off');
});

test('une charge utile douteuse reste affichable sans lien dangereux', () => {
  assert.equal(L.normalizePayload('pas du JSON').title, 'Totem');
  assert.equal(L.normalizePayload('pas du JSON').body, 'pas du JSON');
  assert.equal(L.normalizePayload(null).title, 'Totem');
  assert.equal(L.normalizePayload('{"title":"  "}').title, 'Totem');
  const message = L.normalizePayload({
    title: 'T',
    body: 42,
    url: 'javascript:alert(1)',
    tag: 'avec espace',
    actions: [
      { label: 'Mal', url: 'javascript:alert(1)' },
      { label: 'Data', url: 'data:text/html,x' },
      { label: '', url: 'https://example.com' },
      null,
      { label: 'Waze', url: 'https://waze.com/ul?ll=1,2&navigate=yes', kind: 'autre' },
    ],
  });
  assert.equal(message.body, '');
  assert.equal(message.url, null);
  assert.equal(message.tag, '');
  assert.equal(message.actions.length, 1);
  assert.equal(message.actions[0].label, 'Waze');
  assert.equal(message.actions[0].kind, null);
  assert.equal(L.normalizePayload({ url: 'https://waze.com/ul?ll=1,2' }).url, 'https://waze.com/ul?ll=1,2');
});

test('réglages Supabase : trois valeurs ou aucune, https, jamais la clé secrète', () => {
  assert.deepEqual(L.validateSupabase({}).config, null);
  assert.equal(L.validateSupabase({}).error, null);
  assert.match(L.validateSupabase({ url: 'https://abc.supabase.co' }).error, /trois champs/);
  assert.match(L.validateSupabase({ url: 'http://abc.supabase.co', key: 'k', token: 't' }).error, /https/);
  assert.match(L.validateSupabase({ url: 'https://abc.supabase.co/rest/v1', key: 'k', token: 't' }).error, /https/);
  assert.match(L.validateSupabase({ url: 'https://abc.supabase.co', key: 'sb_secret_x', token: 't' }).error, /Clé refusée/);
  const ok = L.validateSupabase({ url: ' https://abc.supabase.co/ ', key: 'sb_publishable_x', token: ' jeton ' });
  assert.equal(ok.error, null);
  assert.deepEqual({ ...ok.config }, { url: 'https://abc.supabase.co', key: 'sb_publishable_x', token: 'jeton' });
});

const jwt = (claims) =>
  ['{"alg":"HS256","typ":"JWT"}', JSON.stringify(claims)].map((part) => Buffer.from(part).toString('base64url')).join('.') + '.signature';

test('seules la clé publishable et une clé JWT anon sont acceptées', () => {
  assert.equal(L.isPublicKey('sb_publishable_AbC-12_x'), true);
  assert.equal(L.isPublicKey(jwt({ iss: 'supabase', ref: 'abc', role: 'anon' })), true);
  assert.equal(L.isPublicKey(jwt({ iss: 'supabase', ref: 'abc', role: 'service_role' })), false);
  assert.equal(L.isPublicKey(jwt({ iss: 'supabase', ref: 'abc' })), false);
  assert.equal(L.isPublicKey('sb_secret_abc'), false);
  assert.equal(L.isPublicKey('sb_publishable_'), false);
  assert.equal(L.isPublicKey('sb_publishable_a b'), false);
  assert.equal(L.isPublicKey('une.cle.quelconque'), false);
  assert.equal(L.isPublicKey('nimportequoi'), false);
  const service = L.validateSupabase({ url: 'https://abc.supabase.co', key: jwt({ role: 'service_role' }), token: 't' });
  assert.equal(service.config, null);
  assert.match(service.error, /Clé refusée/);
  assert.equal(L.validateSupabase({ url: 'https://abc.supabase.co', key: jwt({ role: 'anon' }), token: 't' }).error, null);
});

test('seule une adresse https://<ref>.supabase.co est acceptée, comme dans la CSP', () => {
  const valid = (url) => L.validateSupabase({ url, key: 'sb_publishable_x', token: 't' }).error === null;
  assert.equal(valid('https://abcdefghijklmnopqrst.supabase.co'), true);
  assert.equal(valid('https://ABC.supabase.co/'), true);
  assert.equal(valid('https://supabase.co'), false);
  assert.equal(valid('https://a.b.supabase.co'), false);
  assert.equal(valid('https://abc.supabase.co.example.net'), false);
  assert.equal(valid('https://api.maison.fr'), false);
  assert.equal(valid('https://abc.supabase.co:8443'), false);
  assert.equal(valid('https://moi@abc.supabase.co'), false);
  assert.equal(valid('https://abc.supabase.co/?x=1'), false);
});

test('requête request_all_off et lecture de la réponse', () => {
  const request = L.allOffRequest({ url: 'https://abc.supabase.co', key: 'sb_publishable_x', token: 'jeton' });
  assert.equal(request.url, 'https://abc.supabase.co/rest/v1/rpc/request_all_off');
  assert.equal(request.init.method, 'POST');
  assert.equal(request.init.headers.apikey, 'sb_publishable_x');
  assert.equal(request.init.headers['Content-Type'], 'application/json');
  assert.equal(request.init.headers.Authorization, undefined);
  assert.equal(request.init.body, '{"p_token":"jeton"}');
  assert.equal(L.allOffResult(200).ok, true);
  assert.match(L.allOffResult(401).text, /Jeton refusé/);
  assert.equal(L.allOffResult(500).ok, false);
});

test('comparaison de la clé d’un abonnement existant', () => {
  const bytes = L.base64UrlToBytes(serverKey);
  assert.equal(L.sameKey(bytes.buffer, serverKey), true);
  assert.equal(L.sameKey(bytes.buffer, p256dh), false);
  assert.equal(L.sameKey(null, serverKey), false);
});
