# Notifications iPhone par la PWA Totem

Totem (l'iPad) envoie ses notifications à l'iPhone sans service tiers : l'iPhone installe une petite web app, la **PWA Totem** (`https://erkin0xx.github.io/totem/`), qui s'abonne au service push d'Apple. L'iPad chiffre et signe chaque message lui-même (décision 008). ntfy reste disponible en secours.

Ce qui circule et où :

- **La clé publique de l'iPad** : dans le QR code, après le `#` de l'adresse. Le navigateur n'envoie jamais cette partie au serveur. Elle n'est pas secrète.
- **La clé privée de l'iPad** : née sur l'iPad, dans son trousseau. Elle n'en sort jamais.
- **Le texte d'appairage** (adresse d'abonnement et clés de l'iPhone) : il permet d'écrire sur l'iPhone. Il passe de l'iPhone à l'iPad par le presse-papiers ou AirDrop, puis reste dans le trousseau de l'iPad. Ne le colle nulle part ailleurs.
- **L'URL Supabase, la clé publishable et le jeton « Éteindre »** (facultatifs) : seulement dans la PWA, sur l'iPhone.

Il faut iOS 16.4 ou plus récent sur l'iPhone.

## 1. Installer la PWA sur l'iPhone

1. Sur l'iPad : Totem, Réglages, **Notifications iPhone**. Le canal doit être **PWA (Web Push)**. Un QR code s'affiche, avec le lien en dessous.
2. Sur l'iPhone : ouvre l'appareil photo, vise le QR code et touche le lien proposé. La page s'ouvre dans **Safari** (pas dans une autre app).
3. Étape 2 de la page, « Clé de l'iPad » : elle doit indiquer « Clé reçue ». Touche **Copier la clé** par précaution (voir l'étape 5).
4. Touche le bouton **Partager** de Safari, puis **Sur l'écran d'accueil**, puis **Ajouter**. Une icône Totem apparaît sur l'écran d'accueil.
5. Ferme Safari et ouvre **Totem depuis l'icône de l'écran d'accueil**. La première étape doit afficher « Totem est ouvert depuis l'écran d'accueil ».
   - Si l'étape « Clé de l'iPad » demande une clé : colle celle copiée à l'étape 3 (bouton **Coller**, puis **Enregistrer la clé**). Tu peux aussi coller le lien complet affiché sous le QR code de l'iPad. L'app de l'écran d'accueil n'a pas les mêmes données que Safari : c'est normal.

## 2. Activer et appairer

1. Dans la PWA (ouverte depuis l'écran d'accueil), touche **Activer les notifications**, puis **Autoriser**.
2. L'étape « Appairer l'iPad » affiche un long texte qui commence par `totem-push:v1:`. Touche **Copier**.
3. Sur l'iPad, Réglages, Notifications iPhone, section **Texte d'appairage** : touche **Coller** (le presse-papiers universel fait passer le texte de l'iPhone à l'iPad si les deux sont sur le même compte iCloud avec Bluetooth et Wi-Fi activés). Sinon, envoie le texte à l'iPad par AirDrop ou dans une note, puis colle-le dans le champ.
4. Touche **Enregistrer l'appairage**. La section Abonnement affiche « Appairé le … » et l'hôte `web.push.apple.com`.

Messages d'erreur possibles au collage :

| Message | Cause | Que faire |
| --- | --- | --- |
| « Ce n'est pas un texte d'appairage Totem » | Autre chose dans le presse-papiers | Recopie le texte depuis la PWA. |
| « Texte d'appairage abîmé » | Texte coupé ou modifié | Recopie-le en entier avec le bouton Copier. |
| « Texte d'appairage incomplet » | Abonnement mal formé | Touche « Réactiver les notifications » dans la PWA, puis recopie. |
| « L'iPhone s'est abonné avec une ancienne clé » | Les clés de l'iPad ont changé depuis | Rescanne le QR code, réactive les notifications, recopie. |
| « Service push inconnu » | Adresse d'abonnement hors d'Apple, Google ou Mozilla | Recopie le texte depuis la PWA Totem, jamais depuis une autre source. |

## 3. Tester

1. Sur l'iPad : **Envoyer un test**. Réponse attendue : « Envoyé. Vérifie l'iPhone. »
2. Sur l'iPhone : la notification « Test de Totem » arrive, même écran verrouillé.
3. Touche-la : la PWA s'ouvre sur le message. Il figure aussi dans « Derniers messages ».

Le mode Démo n'envoie rien : passe le domaine Notifications en Réel (Réglages, Démo) pour un vrai test.

À vérifier une fois sur l'iPhone :

- notification reçue PWA fermée, iPhone verrouillé ;
- toucher la notification ouvre bien la PWA sur le message ;
- notifications toujours reçues après un redémarrage de l'iPhone ;
- le bouton « Éteindre » d'une notification « Lampes oubliées » (voir paragraphe 5) ;
- la notification « Raccourcis Totem » remplit la carte « Raccourcis iPhone » de la PWA ;
- le bouton « Régler les alarmes » d'une notification « Réveils de demain » lance le raccourci.

## 4. Dépannage

| Symptôme | Piste |
| --- | --- |
| Bouton « Activer » grisé dans Safari | Normal : il ne marche que depuis l'icône de l'écran d'accueil. |
| « Notifications refusées » | Réglages de l'iPhone, Notifications, Totem : autoriser. |
| Test : « iPhone non appairé » | Colle le texte d'appairage dans les Réglages de Totem. |
| Test : « Abonnement expiré » (404 ou 410) | Apple a oublié l'abonnement (PWA supprimée, données effacées). Réappaire (paragraphe 6). |
| Test : « Signature VAPID refusée (403) » | Horloge de l'iPad fausse, ou clés changées depuis l'appairage. Vérifie l'heure, sinon régénère les clés et réappaire. |
| Test : « Trop d'envois (429) » | Apple limite le débit : réessaie plus tard. |
| Test : « Message trop gros (413) » | Ne devrait pas arriver : Totem raccourcit le texte. À signaler. |
| Test envoyé mais rien sur l'iPhone | Mode Concentration, notifications de Totem désactivées, ou l'iPhone hors ligne (le message attend 12 h au plus). |
| La notification arrive mais toucher n'ouvre pas le message | Ouvre la PWA : le message est dans « Derniers messages ». |

L'état du canal apparaît aussi dans Réglages, État des services, ligne Notifications.

## 5. Les notifications à bouton

iOS n'affiche pas de bouton dans une notification Web Push. Touche la notification : la PWA s'ouvre sur le message et ses boutons. Trois cas ci-dessous : « Lampes oubliées », « Raccourcis Totem » et « Réveils de demain ».

### « Lampes oubliées » : le bouton Éteindre

Touche la notification « Lampes oubliées » : la PWA s'ouvre sur le message avec un bouton **Éteindre**.

- **Sans réglage** : Éteindre ouvre le raccourci iPhone `Totem Éteindre` (voir `docs/raccourcis.md`, paragraphe 5), qui demande confirmation puis appelle Supabase.
- **Avec les réglages facultatifs de la PWA** (en bas de la page : adresse du projet, clé publishable, jeton « Éteindre ») : Éteindre demande « Éteindre toute la maison ? » puis appelle lui-même `request_all_off`, sans passer par Raccourcis. En cas d'échec, un bouton « Ouvrir le raccourci » apparaît.

Pour ces réglages, utilise le même jeton « Éteindre » que le raccourci, ou mieux un jeton dédié (`iphone-pwa`, scope `all_off`) inséré comme au paragraphe 2 de `docs/raccourcis.md` : il se révoque seul. La PWA n'accepte que la clé publishable (`sb_publishable_...`) ou l'ancienne clé `anon`, et une adresse de la forme `https://<projet>.supabase.co` : elle refuse la clé secrète, `service_role` et les domaines personnalisés.

### « Raccourcis Totem » : les raccourcis à ajouter

Sur l'iPad, Réglages, Raccourcis iPhone, **Envoyer la liste à l'iPhone** envoie une notification « Raccourcis Totem » (« 3 raccourcis à ajouter »). Elle porte les liens de partage iCloud saisis sur l'iPad, jamais de jeton. La PWA garde la dernière liste reçue et l'affiche dans sa carte « Raccourcis iPhone », avec un bouton **Ajouter le raccourci** par lien et **Copier le lien** en secours. Elle n'accepte que des liens `https://www.icloud.com/shortcuts/...`.

- Il faut le canal PWA : sur ntfy, le bouton d'envoi est grisé.
- Une liste vide (aucun lien saisi) retire les raccourcis de la PWA.
- La notification expire au bout de 12 heures : si la carte ne se remplit pas, renvoie la liste.

Voir `docs/raccourcis.md`, paragraphe 11, et la décision 025.

### « Réveils de demain » : le bouton Régler les alarmes

Quand tu enregistres sur Totem un choix de réveils qui change quelque chose, l'iPad envoie une notification « Réveils de demain » (« Mercredi 9 décembre : 7:15. Touche pour régler les alarmes de l'iPhone. »). Touche-la : la PWA s'ouvre sur le message avec un bouton **Régler les alarmes**, qui lance le raccourci « Réveils de demain » (`shortcuts://run-shortcut?name=R%C3%A9veils%20de%20demain`). Le raccourci lit le choix dans Supabase avec son propre jeton : la notification n'en porte aucun.

Pas de notification pour le choix posé par défaut : l'automatisation de 22 h 30 (ou à la mise en charge) l'applique. Voir `docs/raccourcis.md`, paragraphe 12, et la décision 026.

## 6. Réappairer

À faire après un « Abonnement expiré », un changement d'iPhone, une PWA supprimée de l'écran d'accueil, ou si tu as touché **Régénérer les clés** sur l'iPad.

1. Si les clés ont été régénérées : rescanne le nouveau QR code avec l'iPhone. La page s'ouvre dans Safari : touche **Copier la clé**. Ouvre ensuite la PWA depuis l'écran d'accueil, touche **Changer de clé**, colle et enregistre. Inutile de la réinstaller.
2. Dans la PWA : **Réactiver les notifications**, puis **Copier**.
3. Sur l'iPad : colle le texte et **Enregistrer l'appairage**.
4. **Envoyer un test**.

**Régénérer les clés** (avec confirmation) invalide l'appairage en cours : l'iPhone ne reçoit plus rien jusqu'au réappairage. C'est la chose à faire si tu crois qu'un texte d'appairage a fuité.

## 7. Canal de secours ntfy

ntfy reste disponible en secours, à retirer après validation de la PWA. Réglages, Notifications iPhone, canal **ntfy (secours)** : la section du sujet ntfy réapparaît (app ntfy abonnée au sujet). L'appairage PWA reste en mémoire et resservira en repassant sur PWA.

## 8. Publication de la PWA

Le workflow `.github/workflows/pages.yml` publie `pwa/` sur GitHub Pages à chaque push sur `dev` ou `main` qui la modifie. À régler une fois dans le dépôt : Settings, Pages, Source « GitHub Actions » ; Settings, Environments, `github-pages`, ajouter `dev` aux branches autorisées. Les tests de la PWA se lancent sur le Mac avec `node --test pwa/tests/*.test.mjs`.
