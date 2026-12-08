# 025 Raccourcis iPhone : liens iCloud saisis sur l'iPad, QR codes et liste envoyée à la PWA

Date : 8 décembre 2026. Statut : adoptée (lot D7 Raccourcis iPhone).

## Contexte

Décisions du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`, section 7 et réponses d'Erki) : les raccourcis iPhone de `docs/raccourcis.md` doivent pouvoir s'ajouter d'un toucher depuis la PWA de l'iPhone, et depuis un QR code affiché dans les Réglages de l'iPad (pour l'iPhone de sa copine). Leur source : des liens de partage iCloud saisis une fois dans les Réglages et gardés sur l'iPad. Aucune valeur propre à Erki (URL ou clé Supabase, jeton) ne doit être en dur, ni dans le dépôt, ni dans la PWA, ni dans un raccourci partagé.

## Décisions

1. **Catalogue fixe** (`ShortcutCatalog`, `Core/Shortcuts/`) : Totem Arrivée, Totem Départ, Totem Éteindre, Mot pour Totem, Ajouter aux courses, et un emplacement « Réveils de demain » (identifiant `reveils-demain`, `ShortcutCatalog.wakeAlarmsID`) que le lot D8 branchera. Nom et description viennent du code ; seul le lien se saisit. Pas d'ajout libre : chaque raccourci correspond à une recette de `docs/raccourcis.md`.
2. **Liens dans les réglages locaux, pas dans le trousseau** (`TotemSettings.shortcuts`, `ShortcutSettings`) : un lien de partage ne porte aucun secret. Décodage tolérant, un lien illisible est écarté.
3. **Validation** (`ShortcutLinkRules`, testée) : seul `https://www.icloud.com/shortcuts/<identifiant>` est accepté, ramené à cette forme (sans `https://`, sans `www.`, `http`, `/` final, requête ou fragment tolérés à la saisie). Identifiant de 16 à 64 caractères alphanumériques. Tout autre hôte, chemin, port ou identifiant est refusé : le lien finit dans un QR code et dans la PWA, il ne doit mener qu'à la page d'import d'Apple. Un lien refusé ou effacé est retiré tout de suite, pour qu'aucun QR ne montre un lien que le champ ne montre plus.
4. **Section « Raccourcis iPhone » des Réglages** : une section par raccourci (nom, description, champ du lien, QR code de 48 pt dans une cible de 60 pt), message d'erreur quand le champ quitte le focus sur un lien refusé. Un toucher sur le QR l'ouvre en plein écran (QR de 440 pt, comme celui du Wi-Fi), avec des flèches pour passer d'un raccourci renseigné à l'autre. Les Réglages restent une liste système en mode sombre (décision 019) ; le plein écran est opaque, sans verre. QR généré par `WifiQRCode` (Core Image), réutilisé tel quel.
5. **La PWA reçoit la liste par Web Push** (`ShortcutPushRules`, `PushMessage.shortcuts`) : le bouton « Envoyer la liste à l'iPhone » envoie une notification « Raccourcis Totem » dont la charge utile porte un champ `shortcuts` (nom, lien, description). Le service worker garde la dernière liste reçue dans IndexedDB (magasin `meta`, base passée en version 2) ; la page l'affiche dans une carte « Raccourcis iPhone », un bouton « Ajouter le raccourci » par lien, et le message lui-même montre aussi la liste. La PWA relit chaque lien avec la même règle que l'iPad avant d'en faire un bouton. Un JSON de référence est vérifié des deux côtés (test Swift et test node).
6. **Pas de Supabase pour ce lot, donc pas de migration `0006`.** Comparaison :
   - *Table ou ligne de configuration lisible par la PWA* : toutes les tables sont fermées au rôle `anon` (migrations 0001 à 0005), seules des RPC à jeton sont ouvertes. Il faudrait ouvrir une table en lecture publique, ou une RPC de plus avec un jeton de plus dans la PWA, qui n'a aujourd'hui que des réglages Supabase facultatifs (jeton « Éteindre »). Et l'iPad devrait écrire la liste, connecté.
   - *Fragment de l'URL d'appairage* : ne sert qu'une fois ; un lien saisi après l'appairage n'arriverait jamais.
   - *Web Push* : canal déjà en place (décision 008), chiffré de bout en bout pour le seul iPhone appairé, sans serveur, sans migration, sans RLS à toucher, sans valeur en dur. La charge tient largement dans 4 Ko (catalogue complet testé). Limite acceptée : il faut renvoyer la liste après un changement de lien, et seul l'iPhone appairé la reçoit ; l'iPhone de sa copine passe par les QR codes de l'iPad.
7. **ntfy ne porte pas la liste** : le bouton d'envoi est grisé sur le canal ntfy, avec l'explication.
8. **Valeurs personnelles par les questions d'import.** Les raccourcis partagés demandent l'adresse du projet, la clé publishable et le jeton à l'ajout (« Questions d'importation » de Raccourcis) : Apple vide ces champs dans la copie partagée. La recette est dans `docs/raccourcis.md`, paragraphe 11.
9. **Debug** : `-TotemDemoShortcuts YES` pose des liens factices (identifiants en zéros, jamais de vrais liens) sur les cinq premiers raccourcis ; `-TotemShortcutQR <identifiant>` ouvre le QR de ce raccourci en grand dans la section (avec `-TotemScreen settings -TotemSettingsSection iPhoneShortcuts`). Tout est sous `#if DEBUG`.

## Piste pour plus tard : fichiers `.shortcut` signés

Générer les raccourcis dans le dépôt (plist), les signer sur le Mac avec `shortcuts sign --mode anyone --input X.shortcut --output X-signe.shortcut`, les publier avec la PWA et les ouvrir par `shortcuts://import-shortcut?url=...&name=...`. Avantages : raccourcis versionnés, plus de copie à la main, mêmes questions d'import. À tester : la signature demande un compte iCloud connecté sur le Mac et l'action « Obtenir le contenu de l'URL » dans le format plist ; le catalogue et la PWA n'auront qu'à remplacer le lien iCloud par l'adresse du fichier.

## Conséquences

- Un raccourci modifié sur l'iPhone garde son ancien lien iCloud, qui montre l'ancienne version : il faut le repartager, coller le nouveau lien et renvoyer la liste.
- À vérifier sur l'iPhone : depuis la PWA installée, le bouton (lien en `target="_blank"`) ouvre Safari puis Raccourcis ; si la vue intégrée s'ouvre à la place, « Obtenir le raccourci » y reste disponible.
- Le lot D8 trouvera son raccourci par `ShortcutCatalog.wakeAlarmsID` et pourra en ouvrir le nom dans une notification.
