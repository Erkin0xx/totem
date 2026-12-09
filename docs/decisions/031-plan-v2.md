# 031. Plan v2 : la page des lumières

Date : 9 décembre 2026. Lot `lot2/plan`. Complète la décision 029 (accueil v3, carte des lampes) et la révision « File Hue » de la décision 004.

## Contexte

La page Plan montrait le plan dessiné de l'appartement (12 x 8 m, quadrillage d'un mètre) avec chaque lampe à sa place. Avec les deux pièces d'Erki (Salon, Chambre) et cinq lampes, c'était un grand rectangle presque vide : pas d'interrupteur de pièce, pas de luminosité de pièce, pas de scène, et la prise du chargeur se basculait d'un toucher comme une lampe. Erki veut une vraie page des lumières, cohérente avec l'accueil mais plus riche, finie « comme si Apple l'avait faite » : l'app Maison et le centre de contrôle.

## Décisions

### 1. Deux vues, les pièces d'abord

Un sélecteur « Pièces | Plan » dans l'en-tête, à côté de « Tout éteindre ».

- **Pièces** (vue de repos, rétablie au retour à l'accueil) : une grande carte par pièce.
- **Plan** : le plan dessiné, inchangé dans son fonctionnement (toucher, appui long, « Placer les lampes »). Sa consigne (`PlanHint.text`) passe sous le plan, à gauche des dimensions ; l'en-tête garde la place des actions.

Le plan est gardé, pas supprimé : il dit où est une lampe, c'est de là que part le placement, et les réglages de taille, le stockage des positions et la décision 023 en dépendent. Mais il ne sert pas à commander la maison au quotidien.

Le titre de la page reste « Plan », comme le dock le nomme (`Page.plan`, hors de ce lot). Renommer la page « Lumières » serait plus juste ; à décider avec Erki, en même temps que le dock.

### 2. La carte d'une pièce

De haut en bas :

- **En-tête** : rond de la couleur réelle de la pièce, nom, état (« 52 % », « 2 sur 3 », « Éteinte », « Injoignable », mêmes mots que l'accueil), et l'interrupteur de l'accueil (`PowerSwitch`, `RoomSwitchStyle`, réutilisés sans changement). Pour VoiceOver, le nom est un titre ; l'état n'y est pas répété, l'interrupteur juste après le lit déjà.
- **Curseur vertical et scènes**, côte à côte, sur toute la hauteur qui reste :
  - le curseur (`RoomBrightnessSlider`) est celui du centre de contrôle : remplissage de la couleur réelle de la pièce, qui monte du bas, picto soleil. Tout en bas, la pièce s'éteint, comme au centre de contrôle (`PlanRules.roomPatch`). Le glissement est relatif, suivi par `SliderDrag` comme le curseur de volume : un toucher seul ne change rien, et revenu d'une butée, le doigt agit tout de suite. L'axe est décidé une seule fois par geste (`VerticalSliderDrag`, testée) : après 10 pt de course, vertical si |dy| > 1,5 × |dx|, sinon horizontal, et un geste jugé horizontal ne touche plus jamais au curseur. Le geste est un recognizer UIKit (`VerticalSliderGesture`), comme le glissement du dock : un `DragGesture` sur le curseur gardait les balayages qui y commencent, la page ne tournait dans aucun sens ; avec le recognizer, elle tourne dans les deux sens et le niveau ne bouge pas, tandis qu'un glissement vertical change le niveau sans tourner la page (test d'interface jetable au simulateur, sur les deux versions). Le recognizer attend la décision, puis commence ou échoue ; les défilements attendent son échec et prennent le balayage depuis le début du doigt. Il passe par le même throttle que les curseurs de l'accueil (`ThrottledSender`, 250 ms, la dernière valeur au relâcher ou à l'annulation), sans toucher `ThrottledSlider` ;
  - les scènes : deux grandes tuiles, puis « N autres scènes » s'il en reste, qui ouvre la feuille de choix ; trop étroit pour le texte (trois cartes côte à côte), le bouton ne montre que l'ellipse et le compte. Choix des deux tuiles (`PlanRules.scenes`, testée) : pour chaque place, le mode de l'accueil s'il est dans cette pièce, sinon une scène de la pièce dont le nom ressemble au mode (Chaleureux, Jour, `HomeModeRules.matches`) ; une place restée vide prend la première scène restante. La chambre d'Erki montre donc Chaleureux et Nuit. Une pièce à une seule scène montre la luminosité en grand dans la seconde place ; sans scène, « Aucune scène, à créer dans l'app Hue ». Picto d'après le nom (`PlanRules.sceneSymbol`). Limite connue : les scènes de zone (sans pièce, `HueScene.roomId` nil) n'apparaissent pas sur la page ; Erki n'en a pas. S'il en crée, elles iront dans une feuille « Scènes de la maison » de l'en-tête.
- **Lampes** en tuiles carrées, à la manière de l'app Maison : de leur couleur réelle quand elles sont allumées, en aplat sinon. Toucher : allumer ou éteindre ; appui long : réglage complet (`LampControlPanel` : luminosité, couleur, blanc, effets). Une lampe injoignable s'ouvre sur son réglage, qui dit pourquoi. Au-delà de deux lignes (trois en liste), la grille défile dans sa carte, panneau immobile.

**La prise du chargeur n'a pas de tuile** (`HueHomeRules.shownLights`) : seule la règle de charge la pilote (décision 004). Elle reste sur le plan dessiné, mais son toucher n'y coupe plus l'alimentation de l'iPad : une seule règle pour les tuiles et le plan (`PlanRules.tap(_:chargerId:)`, testée) ouvre son réglage, qui ne montre que son état, interrupteur grisé, avec la mention « seule la règle de charge l'allume ou l'éteint » : ni luminosité, ni couleur, ni effets. Une pièce qui ne contient que la prise n'a pas de carte. Les lampes rangées dans aucune pièce ont leur carte « Autres lampes » (`PlanRules.entries`) : rien n'est perdu.

### 3. Mise en page

`PlanRules.layout`, testée.

- **Jusqu'à trois pièces** : une carte par pièce, côte à côte, sur toute la hauteur. Rien ne défile, les cartes gardent leur verre. Avec les deux pièces d'Erki, chaque carte fait la moitié de l'écran : un curseur de 124 pt de large sur environ 350 de haut, deux tuiles de scène, une ligne de lampes. La page est pleine sans être étirée.
- **Au-delà** (`-TotemDemoRooms 5`) : liste des pièces à gauche (nom, état, interrupteur ; les lignes se partagent la hauteur, de 72 à 112 pt, `PlanRules.listRowHeight`), grande carte de la pièce choisie à droite. Par défaut la première allumée, retenue une fois montrée : basculer les interrupteurs de la liste ne change pas la grande carte. Pourquoi pas une grille qui défile : un curseur vertical dans un défilement vertical se dispute le geste, et une grille de cinq cartes donnait des cartes trop petites pour un curseur lisible.

### 4. « Tout éteindre »

En haut à droite, place des actions dans iPadOS, dans les deux vues. « Tout allumer » quand rien n'est allumé, grisé quand il n'y a rien à commander. Même règle et même verrou que l'interrupteur général de l'accueil (`HueHomeRules.allSwitch`, `HueAllSwitchGuard`).

### 5. Commandes : rien de nouveau

Tous les gestes passent par le service et ses règles existantes, via `hue.perform` : `setRoom(id, LightPatch(on:))` pour l'interrupteur, `setRoom(id, LightPatch(on: true, brightness:))` pour le curseur, `LightPatch(on: false)` quand il touche le bas (depuis le lot Finitions Hue, la luminosité seule pour une pièce déjà allumée, même en partie : décision 004), `setLight` pour une lampe, `activateScene` pour une scène, `allOff` et `allOn` pour l'en-tête. La file Hue (« le dernier geste sur une pièce gagne ») s'applique telle quelle.

**Scène en cours** : même marque que les modes de l'accueil (`HomeModeMark`, `HomeModeRules.isActive`), une par pièce, tuile en blanc plein. Le lanceur est commun à l'accueil et au Plan (`SceneLauncher`, testé avec le service de démo et une horloge injectée), chaque page a le sien : une scène lancée de l'accueil n'est pas marquée sur le Plan, et inversement. L'accueil garde une seule marque pour ses deux modes, qui peuvent venir de deux pièces (lancer l'un efface l'autre, comme avant) ; le Plan en a une par pièce. `activateScene` rend faux quand la scène a été remplacée dans la file avant de partir par autre chose (autre scène de la pièce, pièce éteinte entre-temps ; la même scène relancée d'ailleurs compte comme partie depuis le lot Finitions Hue) : le lanceur efface alors la marque, au lieu de marquer une scène qui n'est jamais partie. Ce n'est pas un échec : rien ne s'affiche.

### 6. Couleurs et verre

- Couleurs de données seulement (décision 019 point 8) : remplissage du curseur, rail de l'interrupteur, tuiles allumées, rond des pièces. Une seule couleur d'état : l'alerte (lampe ou pont injoignable, commande en échec), lue par `ScreenColorBudget`.
- Le réglage d'une lampe perd son interrupteur vert (`TotemSwitchStyle`, couleur d'état « positif ») au profit de `PowerSwitch` à la couleur de la lampe.
- Un seul verre par carte ; curseur, tuiles et boutons en aplat ; rien d'animé au repos ; 40 pt libres en bas pour la poignée du dock.

### 7. Debug

- `-TotemPlanView plan` : la vue Plan au lancement (`-TotemPlanPlacing YES` y mène aussi).
- `-TotemPlanLamp demo-lampadaire` : ouvre le réglage de cette lampe.
- `-TotemPlanRoom demo-chambre` : la pièce de la grande carte, en liste.
- `-TotemPlanScene demo-chaleureux` : lance cette scène, pour capturer la tuile marquée.
- `-TotemDemoUnreachable demo-plafonnier` : rend cette lampe de démo injoignable (`DemoHueService`).
- `-TotemDemoOnlyRoom demo-salon` : ne garde que cette pièce de démo ; `-TotemDemoLooseLamp YES` ajoute une lampe sans pièce (carte « Autres lampes »).

Pages vides : squelettes seulement pendant la première lecture du pont ; pont pas relié, la page montre sa carte « Relier le pont » ; pont lu sans pièce, « Aucune pièce ».

## À vérifier sur l'iPad 6

- Le curseur vertical au doigt : un glissement vertical ne tourne pas la page, un glissement horizontal commencé dessus la tourne ; aucune saccade sur l'A10 pendant le geste.
- Le curseur et l'interrupteur d'une pièce avec le vrai pont : la file suit, sans valeur perdue au relâcher.
- Appui long sur une tuile : le réglage s'ouvre sans allumer ni éteindre la lampe.
- VoiceOver : interrupteurs, curseur ajustable (« Éteinte », « 52 % »), tuiles avec leur action « Régler », sélecteur « Pièces | Plan ».
