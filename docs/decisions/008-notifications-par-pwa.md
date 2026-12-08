# 008 Notifications iPhone par une PWA et Web Push, envoyées par l'iPad

Date : 8 décembre 2026. Statut : adoptée, remplace la décision 007.

## Contexte

Le compte développeur gratuit interdit à une app native de recevoir des notifications push (APNs). ntfy contournait cette limite, avec deux défauts : un sujet lisible par quiconque le devine et un service tiers de plus. Depuis iOS 16.4, une web app ajoutée à l'écran d'accueil reçoit des notifications Web Push par le service d'Apple, sans compte développeur.

## Décisions

1. **PWA statique** dans `pwa/` (HTML, CSS, JavaScript sans bibliothèque), publiée sur GitHub Pages (`https://erkin0xx.github.io/totem/`) par un workflow. Aucun code ne tourne côté serveur, aucun secret dans le dépôt.
2. **L'iPad envoie lui-même** à l'adresse d'abonnement d'Apple : chiffrement RFC 8291 (`aes128gcm`, RFC 8188) et authentification VAPID RFC 8292 (JWT ES256), avec CryptoKit. Aucune dépendance ajoutée. Le `sub` du JWT est l'URL de la PWA, pas une adresse e-mail.
3. **Clés et abonnement dans le trousseau de l'iPad** : clé privée VAPID générée sur l'iPad ; adresse d'abonnement et clés `p256dh` et `auth` de l'iPhone, qui permettent d'écrire sur l'iPhone. Seule la clé publique VAPID sort de l'iPad.
4. **Appairage sans serveur** : l'iPad affiche un QR code vers la PWA, clé publique dans le fragment de l'URL (jamais envoyé au serveur). La PWA, une fois sur l'écran d'accueil, s'abonne puis affiche un texte d'appairage à copier ; on le colle dans les Réglages de Totem (presse-papiers universel ou AirDrop). Si la clé publique n'a pas survécu à l'ajout à l'écran d'accueil, la PWA propose de la coller.
5. **Pas de boutons dans la notification** : iOS ne les affiche pas pour Web Push. Toucher la notification ouvre la PWA sur le message et ses actions (« Éteindre »). L'action ouvre le raccourci iPhone ; si la PWA a reçu l'URL Supabase, la clé publishable et un jeton, elle appelle elle-même la RPC `request_all_off`. Ces trois valeurs restent dans le stockage de la PWA sur l'iPhone.
6. **Expiration** : un 404 ou 410 d'Apple marque l'abonnement comme expiré et les Réglages demandent de réappairer. Le JWT vit 12 h au plus, régénéré au besoin.
7. **Transition** : la PWA est le canal de notification. ntfy reste en secours dans le code, derrière un réglage, et sera retiré une fois la PWA validée sur l'iPhone d'Erki.

## Conséquences

- Les modèles `NtfyMessage`, `NtfyAction` et `NtfyPriority` deviennent `PushMessage`, `PushAction` et `PushPriority`, communs aux deux canaux.
- La charge utile chiffrée tient en 4 Ko : le texte est tronqué avant chiffrement.
- À tester sur l'iPhone : ajout à l'écran d'accueil, autorisation, réception écran verrouillé, ouverture sur le message, abonnement après redémarrage.
- Plus tard, avec Supabase : la PWA pourra déposer elle-même son abonnement par une RPC, sans copier-coller.
