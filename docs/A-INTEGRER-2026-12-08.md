# Décisions du 8 décembre 2026 à intégrer

Prises avec Erki dans la conversation de cadrage (claude.ai). Elles sont aussi reportées dans `docs/CDC.md` (modifications non commitées, faites pendant une fusion) et dans le document de cadrage : https://claude.ai/artifact/UzBqPMWNkMP5qg4eNvpriz. Planche de maquettes : https://claude.ai/artifact/TEg2fSCNeKbSq5Gtam7U6T.

À faire en premier : terminer la fusion en cours, puis commiter à part `docs/CDC.md` et ce fichier (`docs(cdc): décisions du 8 décembre`). Ensuite faire le plan des écarts avec le code, poser les questions, traiter en lots avec sous-agents et relecture.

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
