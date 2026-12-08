# 006 Livraison : .ipa non signé et source SideStore

Date : 7 décembre 2026. Statut : adoptée ; hébergement de la source en attente d'Erki.

## Contexte

Compte Apple gratuit : profil de 7 jours, 3 apps au plus, pas de signature possible en CI. SideStore signe sur l'iPad et se met à jour depuis une source JSON (format AltStore). SideStore ajoute `.<TEAMID>` à l'identifiant de l'app qu'il installe : une copie installée par Xcode est une autre app.

## Décisions

1. **Workflow `ipa.yml`** sur push vers `main` (et `workflow_dispatch`, qui compile sans publier hors `main`) : runner `macos-26`, XcodeGen téléchargé et vérifié par SHA-256, archive Release non signée avec `CURRENT_PROJECT_VERSION = GITHUB_RUN_NUMBER` (sans numéro de build croissant, SideStore ne voit pas de mise à jour), `.ipa` empaqueté par `scripts/package-ipa.sh`.
2. **Publication** : release `v<version>-<build>` avec `Totem.ipa`, `icon.png` et `source.json`. La source est un fichier de release, servi par `releases/latest/download/source.json` : rien n'est commité par la CI, donc `main` reste un fast-forward de `dev` et aucun workflow ne se relance en boucle.
3. **Sûreté** : actions épinglées par SHA, `contents: write` sur le seul job de publication, jeton seulement sur les étapes qui appellent `gh`, publication une à la fois, une release existante n'est écrasée que par une relance.
4. **Borne** : installer et renouveler Totem par SideStore uniquement.

## En attente

Le dépôt est privé : SideStore ne peut pas lire une release privée. Options : dépôt public ; releases dans un second dépôt public (`SIDESTORE_RELEASE_REPO`, `SIDESTORE_RELEASE_TOKEN`) ; GitHub Pages (`SIDESTORE_DOWNLOAD_BASE_URL`, `SIDESTORE_SOURCE_URL`). À trancher avant la première fusion vers `main`.

Tranché le 8 décembre 2026 : dépôt public. Historique vérifié avant : aucun secret, auteur en adresse noreply GitHub. Seule donnée personnelle visible : le quartier par défaut de la météo (Hippodrome, Toulouse).
