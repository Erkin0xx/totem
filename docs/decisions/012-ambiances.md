# 012 Ambiances : accueil selon le moment, cheminée, ciel du soir

Date : 8 décembre 2026. Statut : adoptée (lot V2-1).

## Contexte

L'accueil de la V1 a une mise en page fixe. La V2 veut qu'il change avec la journée (matin, soirée, nuit, week-end, absence), que d'autres lots puissent y ajouter des cartes sans réécrire celles qui existent, et qu'il tienne toujours sur un écran de 1024 x 768 pt sans défilement. Elle ajoute aussi une ambiance cheminée qui pilote des lampes Hue et une estimation du coucher de soleil.

## Décisions

1. **Moment pur** (`HomeMomentRules`) : matin de 5 h à 10 h (11 h 30 un jour de repos), soirée à partir de 45 min avant le coucher du soleil bornée entre 16 h et 19 h (18 h sans coucher connu), nuit à 23 h, ou à minuit la veille d'un jour de repos ; Bonne nuit force la nuit. Jour de repos d'après le verdict des automatisations (week-end, férié, RTT, CP, JTT, Limoges) ; sans verdict ou sans agenda lisible, le jour de la semaine suffit. Présence absente : mise en page de la maison vide.
2. **Emplacements de cartes** (`HomeCardSlot`) : une énumération, une colonne par emplacement et un rang par moment (`nil` : masquée). Ajouter une carte d'un autre lot = un cas, sa colonne, ses rangs, et une ligne dans `HomePage.card(_:)`. Les cartes gardent leur propre logique de visibilité (une carte sans objet mesure zéro).
3. **Tenir sur un écran** : chaque colonne est un `Layout` (`HomeColumnLayout`) qui place les cartes dans l'ordre à leur hauteur idéale ; l'agenda est la seule carte souple et prend le reste (140 pt au moins). Une carte qui ne tient plus est repliée à hauteur nulle plutôt que coupée ou poussée hors de l'écran. Le calcul est une fonction pure testée (`HomeColumnFit`).
4. **Bascule sobre** : fondu de 0,6 s sur le changement de plan, rien si « Réduire les animations ». Le réglage « Adapter l'accueil » rend la mise en page de la V1 ; un aperçu par moment, non enregistré, permet d'essayer.
5. **Cheminée** : un écran (`Screen.fireplace`, priorité des écrans manuels) ouvert depuis le menu lune, qui bloque la Veille. Feu dessiné en `Canvas` à 15 images par seconde, sans flou ni vidéo, figé si « Réduire les animations ». Lampes de la pièce choisie : effet `fire` (sinon `candle`) de CLIP v2 si la lampe le propose, sinon blanc 2200 K (mirek 454) tamisé, ou orange braise pour une lampe couleur sans blanc réglable. Exclues : la prise du chargeur (décision 004), les lampes injoignables et les prises sans variateur. Pas de vacillement logiciel : il saturerait le pont.
6. **Sortie** : instantané pris avant la première commande (`HueService.snapshot`), rendu à la fermeture (`restore`) après arrêt explicite des effets. Si Bonne nuit ou le voile noir d'absence ferment l'écran, les effets sont seulement coupés : rallumer l'ambiance d'avant contredirait le mode qui a pris la main. L'instantané est aussi écrit sur le disque (`fireplace-snapshot`) : si l'app est tuée pendant le feu, il est rendu au démarrage suivant, après attente du pont (60 s), et oublié au-delà de 12 h.
7. **Pas de nouveau `HouseMode`** : la cheminée n'est pas une commande de Claude ; l'ajouter changerait le contrat des commandes Supabase. À reprendre si on veut la lancer à distance.
8. **Ciel du soir** : le service météo existant demande en plus `cloud_cover_low`, `cloud_cover_mid`, `cloud_cover_high` et `visibility` dans le même appel horaire (aucun appel de plus). Score 0 à 100 interpolé à l'heure du coucher (deux tiers) et une heure avant (un tiers) : nuages bas pénalisants, voile haut ou moyen de 20 à 60 % idéal, couche épaisse ou brume pénalisantes. Terne sous 35, correct, beau dès 55 (ciel dégagé : 70), flamboyant dès 75. Calculé dans `WeatherSnapshot.sunsetSky` sur toutes les heures reçues. Notification iPhone facultative (désactivée par défaut) une heure avant un coucher flamboyant, une fois par jour, mémorisée dans `ambiance-state`.

## Conséquences

- `HomePage.swift` n'appartient plus qu'au lot Ambiances ; les autres lots livrent une carte autonome et l'orchestrateur ajoute son emplacement.
- L'estimation du ciel vaut au-dessus de la maison, pas sur l'horizon ouest : c'est une tendance, pas une promesse.
- Le comportement réel des effets `fire` et `candle` (luminosité, effet conservé après extinction) reste à vérifier sur les lampes d'Erki.
