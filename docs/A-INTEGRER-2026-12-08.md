# Décisions du 8 décembre 2026 à intégrer

Prises avec Erki dans la conversation de cadrage (claude.ai). Elles sont aussi reportées dans `docs/CDC.md` et dans le document de cadrage : https://claude.ai/artifact/UzBqPMWNkMP5qg4eNvpriz. Planche de maquettes : https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T.

État : tous les lots D0 à D8 sont faits, relus et fusionnés dans `v2` (tableau « Lots » en bas). Les décisions sont reportées dans `docs/CDC.md`, `docs/PLAN.md`, `docs/V2.md` et les décisions 019 à 026. Restent les lots de finition F1 et F2 (`docs/PLAN.md`, section 6). Ce fichier reste en place jusqu'à l'accord d'Erki pour l'archiver.

## 1. Design de base : « liquid glass noir »

- Mise en page et textures de l'accueil « Pont » (maquette Pont · Accueil, page « V1 · Base » de la planche) : barre de navigation verticale en verre, grandes cartes arrondies en verre dépoli, liseré clair en haut, ombres douces, halos, bouton principal blanc plein.
- Les couleurs de Pont (rose, violet) ne sont PAS reprises. Palette noire et neutre, valable pour ce thème de base uniquement. La couleur vient des données : couleur réelle des lampes Hue, pochette de l'album.
- Fond noir avec une texture sombre discrète derrière le verre.
- A10 : matériaux statiques seulement, jamais animés ni empilés ; repli en aplat translucide si ça rame.
- 01 Maison claire n'est plus la base : elle passe dans les styles à faire plus tard.

## 2. Peu de texte, des pictos (tous les styles)

- Lecture en un coup d'oeil, pas de phrases : une icône et un chiffre.
- Météo : température actuelle, maximum et minimum. Pas de vent, pas d'humidité, pas de description en toutes lettres.
- Lever et coucher du soleil : petit schéma (arc du soleil, position actuelle, heures aux extrémités).
- Pluie : icône et heure de début, seulement quand il va pleuvoir.
- Même logique ailleurs : bac en pictogramme coloré, statut du jour en pastille, état des lampes par la couleur des tuiles.

## 3. Thèmes

- Un thème porte palette, typographie ET mise en page. Chaque page passe par un point d'entrée par thème qui reçoit les mêmes données ; services et modèles ignorent le thème.
- Styles retenus pour plus tard, définis un par un après la base, chacun avec sa palette et sa mise en page : 01 Maison claire, 06 Suisse, 08 Blueprint noir et blanc, 10 Ma, 12 Instrument, 14 Neumorphe, 21 Riso, 23 Topo (style visuel seulement), 28 Suisse nuit, 29 Papier calque, 30 Instrument clair, 32 Céramique.
- Choix du style dans les Réglages (engrenage sur chaque page), avec aperçu, changement immédiat.

## 4. Écrans

- Pas d'écran de veille. L'accueil reste affiché en permanence et sert de vue de repos, heure en haut à gauche. Après N minutes sans interaction, retour automatique à l'accueil ; seule la luminosité change (selon l'heure et en absence). Retirer l'écran Veille s'il existe.
- Écrans plein écran : garder la mise en page des maquettes Bonne nuit, Invité, Énergie, Courses, Placer les lampes, restylées en liquid glass noir.

## 5. Profils Erki et Invité

- Deux profils. Le mode invité s'active depuis les Réglages du profil Erki. Il se désactive depuis les Réglages du profil Invité avec un code à 4 chiffres choisi par Erki (trousseau).
- En mode invité : QR code du Wi-Fi visible à l'écran, 2 scènes, lecteur simplifié, infos pratiques. Masqués : agenda, messages, énergie, statut du jour, santé, épargne. Réglages réduits à la sortie du mode invité. Le mode survit à un redémarrage de l'app.

## 6. Wi-Fi

- En mode Erki, aucun QR code affiché en permanence. Un bouton Wi-Fi sur chaque page ouvre le QR code dans une fenêtre surgissante, fermée d'un toucher à côté.

## 7. Raccourcis iPhone

- Les notifications passent par la PWA (décision 008), pas ntfy : adapter ce qui parle encore de ntfy dans le CDC.
- Bouton « Ajouter le raccourci » directement dans la PWA, sur l'iPhone : un toucher ouvre l'import dans Raccourcis.
- Sur l'iPad, section « Raccourcis iPhone » des Réglages : liste des raccourcis avec QR code (utile pour le téléphone de sa copine).
- Source des raccourcis : liens de partage iCloud saisis une fois, ou piste à tester : fichiers `.shortcut` générés dans le dépôt et signés sur le Mac avec `shortcuts sign --mode anyone`. Valeurs propres à Erki (URL et clé Supabase, jeton) via les questions d'import, jamais en dur.

## 8. Réveils de demain (V2)

- Erki crée une fois des alarmes dans l'app Horloge de l'iPhone : « Totem 7:15 », « Totem 7:30 », « Totem 8:00 », etc.
- Sur Totem, bouton « Réveils de demain » : cocher les alarmes voulues, enregistré dans Supabase.
- Un raccourci iPhone lit le choix, active les alarmes cochées et désactive les autres (action Raccourcis « Activer ou désactiver l'alarme »). Déclenché tout de suite par une notification de la PWA, et en filet de sécurité par une automatisation (22 h 30 ou mise en charge).
- Si demain est en RTT, CP, Limoges ou jour férié, aucun réveil proposé par défaut.

## 9. Divers

- L'iPad est reparti après une décharge profonde ; version proposée et retenue : iPadOS 17.7.11 (la cible de build reste iOS 17.0).

## Réponses d'Erki et arbitrages (8 décembre, après l'état des lieux du code)

- Navigation : la barre verticale en verre s'ajoute au balayage horizontal ; les points du bas disparaissent.
- Retour à l'accueil après N minutes sans toucher : ferme tout (pages, Réglages, Énergie, QR), sauf cuisine, minuteur qui sonne, Bonne nuit et Invité. Délai réglable, 5 min par défaut, « Jamais » possible.
- Absence : on garde le voile noir actuel (luminosité 0, un toucher le lève).
- Profil Invité : pas de sélecteur de profil. Activation depuis les Réglages d'Erki (le menu lune garde un raccourci, la commande Claude `mode.activate` reste) ; en mode invité, l'engrenage n'ouvre qu'une sortie avec le code à 4 chiffres.
- ntfy : retiré des docs maintenant ; le code garde ntfy en secours jusqu'à la validation de la PWA sur l'iPhone (décision 008).
- Maison claire quitte la liste des styles dès maintenant ; un choix enregistré retombe sur la base.
- Météo : plus de ressenti, vent, humidité ni description ; qualité de l'air et pollens en picto avec niveau coloré. Révisé par la décision 030 (ressenti, vent et UV gardés ; air et pollen retirés).
- Raccourcis iPhone : liens de partage iCloud saisis dans les Réglages, gardés sur l'iPad ; fichiers `.shortcut` signés plus tard.

## Lots

| Lot | Contenu | Après | Branche | État |
| --- | --- | --- | --- | --- |
| D0 Docs ntfy | CDC, PLAN, raccourcis, notifications, spec, décision 007 marquée remplacée | | `lot2/docs-ntfy` | fusionné |
| D1 Socle verre | Thème porteur de typo, matériaux et mise en page ; fond texturé ; cartes et boutons en verre ; Maison claire retirée ; point d'entrée par thème ; spécification « liquid glass noir » appliquée | | `lot2/verre` | fusionné (1242 tests ; décision 019) |
| D2 Veille retirée | Écran Veille supprimé, retour automatique à l'accueil, réglage du délai | | `lot2/veille` | fusionné (1125 tests) |
| D3 Navigation et accueil Pont | Barre verticale en verre, accueil Pont, QR Wi-Fi en fenêtre surgissante ; reprises de D1 : cartes repliées posées à la largeur de leur colonne et en aplat, pastille « +N » hors de la colonne étroite, carte pleine étirée centrée, agenda en lignes entières, vide de nuit entre message et agenda, fond de la feuille « Autres cartes » ; bandeau des messages en verre, statut du jour en pastille | D1 | `lot2/nav` | fusionné (1284 tests ; décision 021) |
| D4 Pictos | Page Météo en pictos (maintenant, pluie, air, pollen, soleil, prévisions, radar, destinations), heure de pluie arrondie aux 5 min, carte Soleil de l'accueil en 284 pt ; statut et bandeau des messages traités en D3 | D1 | `lot2/pictos` | fusionné (1254 tests) Révisé par la décision 030 (ressenti, vent et UV gardés ; air et pollen retirés). |
| D5 Profils | Activation Invité depuis les Réglages, engrenage Invité réduit ; écran Invité (U4) en verre noir | D1 | `lot2/profils` | fusionné (1302 tests ; décision 024) |
| D6 Écrans plein écran | Bonne nuit, Énergie, Courses (nouvel écran `.shopping`, sans colis), Placer les lampes en verre noir ; Invité reporté au lot Profils | D1 | `lot2/ecrans` | fusionné (1268 tests ; décision 023 ; Invité restylé en D5) |
| D7 Raccourcis iPhone | Section des Réglages avec QR, bouton dans la PWA | D0 | `lot2/raccourcis` | fusionné (1318 tests, 18 tests PWA ; décision 025) |
| D8 Réveils de demain (V2) | Migration, interface, règles RTT/CP/fériés, raccourci | D7 | `lot2/reveils` | fusionné (1359 tests, 19 tests PWA ; décision 026 ; migration 0006 à appliquer) |
