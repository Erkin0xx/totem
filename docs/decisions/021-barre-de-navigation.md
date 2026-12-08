# 021 Barre de navigation verticale et QR du Wi-Fi en fenêtre surgissante

Date : 8 décembre 2026. Statut : adoptée (lot D3 Navigation et accueil Pont).

## Contexte

Décisions du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`, sections 1 et 6, réponses d'Erki) : une barre de navigation verticale en verre s'ajoute au balayage horizontal, les points du bas disparaissent ; en mode Erki, le QR du Wi-Fi s'ouvre dans une fenêtre surgissante fermée d'un toucher à côté. Spécification « liquid glass noir », 5.8 : barre de 76 x 728 à 20 pt du bord, un rond de 56 par page, la page affichée en blanc plein, puis les modes, le Wi-Fi et les Réglages ; contenu des pages à 24 pt de la barre.

## Décisions

1. **La barre est à côté des pages, pas par-dessus.** `PagerView` pose la barre (`NavigationRail`) puis le défilement horizontal des pages dans l'espace qui reste (928 pt). Les pages glissent à droite de la barre et ne passent jamais dessous : son flou, unique, reste posé sur le fond immobile et n'est pas recalculé pendant un balayage, ce qui compte sur l'A10. Les pages n'ont plus de place à réserver : `PageScaffold` et l'accueil prennent les marges `pageInsets` (24 à gauche, 20 ailleurs), soit la zone de contenu 884 x 728 de la spécification.
2. **Un seul verre** pour toute la barre (capsule). Ses boutons sont des pictos sans fond ; la page affichée est un rond blanc à picto noir, la pression un voile blanc instantané. Zones tactiles de 76 x 64 : les ronds de 56 gardent le pas de 64 de la spécification (56 + 8), mais la zone couvre l'écart et dépasse les 60 pt.
3. **Pictos des pages** dans `Page.systemImage` ; libellés VoiceOver = titres des pages, trait « sélectionné » sur la page affichée. En bas, après un filet : modes (`moon.fill`, menu Bonne nuit, Cheminée, Invité), QR du Wi-Fi, Réglages. Ils quittent le coin haut droit ; `PageChrome` et `PageIndicator` sont supprimés.
4. **Le QR n'est plus un écran.** `Screen.wifiQR` est supprimé ; `WifiQRPopup` est un état local de `PagerView`, dessiné par-dessus les pages et la barre : voile noir à 55 % (un toucher le ferme, comme l'action « Échap » de VoiceOver), fenêtre opaque `elevated`, rayon 28, jamais de verre. Elle se ferme au retour à l'accueil (`.onHomeReturn`), à l'ouverture d'un écran dédié (Bonne nuit ou Invité déclenchés à distance) et au voile d'absence. Le QR plein écran des Réglages, Wi-Fi invités, reste tel quel (`WifiQRView`, fermeture obligatoire).
5. **Accueil** : la pastille « +N » des cartes repliées passe dans l'en-tête, après les pastilles météo, au format des pastilles (64 pt, verre) ; elle ne prend plus de hauteur à la colonne étroite. Le gabarit refait sa mesure aux largeurs réelles quand une colonne vide a cédé sa largeur (le vide de nuit entre message et agenda venait d'une mesure à 284 pt pour une pose à 884), et garde la première mesure si la seconde change les colonnes occupées. Une carte plus large que sa colonne (contenu de largeur fixe) n'y est plus posée : elle cherche une autre colonne, sinon elle est repliée, au lieu de déborder sur sa voisine. Une carte repliée est posée hors de l'écran à la largeur d'une colonne et à sa hauteur idéale, en aplat. Une carte étirée centre son contenu en hauteur (`Card` sans alignement explicite, sous `cardFillsHeight`).
6. **Agenda en lignes entières** : règle pure `AgendaFit` (testée), lignes de hauteur fixe, au plus quatre événements, « +N » quand la suivante ne tient pas, jamais un titre de groupe seul en bas. Lignes d'une seule ligne de texte (barre de couleur, titre, heure de début ; en cours : point blanc et heure de fin), comme le dit la spécification (4.2).
7. **Messages** : carte en verre, texte sur deux lignes au plus, point blanc et liseré pour un mot récent (plus de badge « Nouveau »), un toucher ouvre la feuille des messages en entier. Feuilles de l'accueil (messages, « Autres cartes ») sur fond opaque `elevated`.
8. **Debug** : `-TotemWifiQR YES` ouvre la fenêtre du QR au lancement, `-TotemFoldedSheet YES` la feuille des cartes repliées dès qu'il y en a une.

## Conséquences

- Les colonnes de la rangée 2 de l'accueil passent de 312 à 284 pt. Une carte qui ne tient pas dans 284 pt est repliée : c'est le cas de la carte Soleil (arc de 200 pt et heure côte à côte) quand la colonne étroite est prise par des cartes datées du jour. Elle doit tenir dans 284 pt (lot D4).
- Les pages qui posaient leurs propres boutons à droite n'ont plus à éviter le chrome.
- Une nouvelle feuille ou fenêtre ouverte depuis une page ferme toujours par `.onHomeReturn` (décision 020).
