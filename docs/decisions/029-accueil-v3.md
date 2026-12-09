# 029. Accueil v3

Date : 9 décembre 2026. Lot `lot2/accueil-v3`. Complète la décision 021 (révision du même jour) et remplace, pour l'accueil, les points de la décision 012 sur les cartes affichées.

## Contexte

Retour d'Erki sur l'accueil : trop de cartes, des tuiles de lampe qui ne disent pas assez vite ce qui est allumé, un agenda limité au jour alors qu'il regarde surtout la semaine, et une pastille air et pollen qui ne sert pas le soir. Il demande cinq changements et ne veut pas de réglage de mise en page : un seul gabarit, choisi et justifié ici.

## Décisions

### 1. Cartes de l'accueil

Restent : lampes, messages, agenda, musique, Soleil du matin (`today`), anniversaires (petite carte, seulement s'il y en a un dans les 7 jours), dates importantes, consommation, Waze. Quittent l'accueil : trajets, poubelles, sport, santé, sorties, coucher du soleil. Ils restent sur leurs pages ; les poubelles passent dans la pastille de contexte et dans l'agenda de la semaine. Les vues de ces cartes, qui ne servaient qu'à l'accueil, sont supprimées ; leurs règles pures restent.

### 2. Gabarit

Un seul gabarit, sans réglage (`HomeGridFit.layout`, testé) :

- En-tête de 128 pt sur deux lignes : la date, puis l'horloge.
- Rangée 1 : les lampes dans l'emplacement large (1,35 part), puis deux colonnes (1 part chacune) où coulent les cartes. La rangée prend la hauteur de son contenu le plus haut, au plus la moitié de la zone : la carte des lampes n'est jamais étirée en demi-écran, et la rangée 2 reçoit le reste.
- Rangée 2, format Semaine : la bande des sept jours sur toute la largeur. Les messages montent alors dans la rangée 1, avant les autres cartes.
- Rangée 2, format Journée : la colonne principale (messages puis agenda du jour) et deux colonnes de cartes.

Pourquoi cette forme : la semaine n'est lisible qu'en largeur (sept colonnes d'environ 130 pt). Les lampes et les cartes courtes tiennent dans une rangée haute de 230 à 290 pt. La règle des cartes seules (décision 021, F2 point 8) ne vaut plus que dans la rangée 2. Dans la rangée 1, resserrée sur son contenu, une carte seule n'est étirée qu'à la hauteur de sa voisine : la petite carte des anniversaires reste visible.

**Repli automatique.** Le format Semaine n'est gardé que si la bande garde au moins 272 pt, de quoi afficher deux rendez-vous par jour. Il faut aussi qu'aucune carte prioritaire ne soit repliée : messages, ou carte datée du jour. Sinon, l'accueil repasse seul au format Journée (`HomeGridFit.keepsWeek`, testée). Sur l'iPad d'Erki, la rangée 1 ne dépasse jamais la moitié de la zone ; le repli vient donc surtout d'une carte prioritaire qui ne trouve pas de place.

Mise en œuvre : l'accueil émet les deux variantes de l'agenda. Le gabarit pose celle du format retenu et met l'autre hors de l'écran à gauche (`unused`). Elle y passe en aplat et sort de l'accessibilité, et elle ne compte pas dans « N de plus ».

### 3. Lampes

- **Une ligne par pièce**, comme dans l'app Maison : rond de la couleur réelle des lampes, nom et état, curseur de luminosité de la pièce, interrupteur.
- **L'interrupteur** est dessiné comme celui d'iOS, avec un rail de la couleur de la pièce. Il dit où il veut aller (allumer ou éteindre) et l'état suit la réponse optimiste du service : un double toucher ne rallume pas ce qu'on vient d'éteindre.
- **Plus de pièce sélectionnée** : chaque curseur règle sa ligne.
- **Pas de « Tout éteindre » ni de « Tout allumer »** jusqu'à quatre pièces. Au-delà, un interrupteur général discret prend place en haut à droite de la carte, et les modes montent à côté de lui pour laisser une ligne de pièce de plus. Les pièces qui ne tiennent pas laissent la dernière ligne à « Autres pièces », qui ouvre le Plan : rien n'est coupé.
- **Deux modes**, « Chaleureux » et « Jour » par défaut, réglables dans Réglages, Lumières, Modes de l'Accueil. Défaut (`HomeModeRules.modes`, testée) : une scène dont le nom ressemble au mode (Chaleureux ou Chaleureuse ; Jour, Lumineux ou Lumineuse ; sans casse ni accents), prise d'abord dans les pièces de l'accueil, sinon les premières scènes. Jamais deux fois la même.
- **Un mode est une scène précise du pont**, pas « la scène de ce nom dans toutes les pièces ». C'est simple et prévisible ; si Erki veut un mode pour toute la maison, il crée une scène de zone dans l'app Hue. Point à revoir avec lui.
- **Mode en cours.** Le pont ne dit pas quelle scène est active. Totem retient le mode qu'il a lancé et relève l'état des lampes de la pièce 2 s après (`HomeModeMark`). Le mode reste marqué tant que la pièce est allumée et que ses lampes gardent cet état, à 5 % près. Un curseur, un interrupteur, l'app Hue ou une automatisation l'effacent. Un mode lancé ailleurs n'est pas marqué.
- **Le bouton « … » disparaît.** Les autres scènes sont à un appui long sur la carte (feuille de choix, action VoiceOver « Autres scènes ») ou sur la page Plan.
- **Les erreurs restent** : pont pas relié (carte dédiée), pièce injoignable (interrupteur grisé, « Injoignable »), commande en échec ou pont injoignable (ligne à la place des modes), prise du chargeur hors état et hors commandes.

### 4. Agenda en deux formats

Réglages, Agenda et travail, « Agenda sur l'accueil : Journée / Semaine ». Le format par défaut est Semaine (`CalendarSettings.homeFormat`).

- **Journée** : rendez-vous du jour avec leurs heures, puis ceux du lendemain matin, comme avant ; anniversaire du jour en tête. Le statut du jour est dans les mots d'Erki : Télétravail, RTT, Congé, Limoges. Les statuts posés en journée entière ne sont plus aussi une ligne.
- **Semaine** (`AgendaWeekRules`, testée) : sept colonnes à partir d'aujourd'hui. Chaque jour montre :
  - son nom court et son numéro ;
  - le ciel, le maximum et le minimum ;
  - son statut, par ordre de priorité : statut posé, puis férié, puis pont. Un pont est un jour ouvré entre un férié et un jour chômé ;
  - deux ou trois rendez-vous, puis « N de plus » ;
  - des points discrets : un cadeau pour un anniversaire, un point de couleur par bac ramassé.

  Aujourd'hui a un fond clair, le week-end est atténué. Un toucher sur un jour ouvre la feuille des statuts, avec ce jour en tête et proposé pour la pose.

### 5. En-tête

- **Air et pollen** quittent l'accueil (page Météo).
- **Pastille de contexte**, la première règle qui s'applique (`HomeHeaderRules.context`, testée, horloge injectée) :
  1. bacs à sortir, la veille du ramassage ; un toucher les marque sortis ;
  2. rendez-vous qui commence dans moins d'une heure ;
  3. le soir (soirée et nuit du moment affiché, ou de 18 h à 4 h sans adaptation), ce qui compte le matin qui vient : son réveil, sinon son premier rendez-vous avant midi, et rien si ce matin est un jour de repos (RTT, congé, férié, d'après les règles des réveils de demain).

  **Écart assumé** : le réveil de demain est déjà sur la pastille d'action « Réveil », toujours visible. La règle 3 passe donc directement au rendez-vous (`wakeShownElsewhere`), pour ne pas écrire deux fois la même heure. La règle pure garde le cas du réveil, testé, si la pastille d'action disparaît un jour.
- **« N de plus »** remplace « +N » : le nombre seul ne disait pas de quoi.
- Toujours quatre pastilles d'information au plus : météo, pluie, contexte, « N de plus ».

### 6. Actions rapides

Réveil (heure de demain ou « Aucun réveil », ouvre Réveils de demain), AirPlay (ouvre directement le choix de sortie d'iOS) et QR Wi-Fi (ouvre le QR des invités par le même chemin que le dock). Ce sont des pastilles de 44 pt de haut, avec une zone de toucher de 60 pt.

**Place choisie : sur la ligne de la date, à droite**, au-dessus des pastilles d'information.

- C'est la place des actions de la barre d'outils dans iPadOS, en haut à droite.
- La ligne de la date était vide à droite. Les actions n'y coûtent que 32 pt de hauteur d'en-tête (96 à 128), contre plus de 50 pt pour une ligne sous l'horloge.
- Les actions (qui font quelque chose) restent séparées des informations (qui disent quelque chose), et l'horloge garde sa taille.

AirPlay : `AVRoutePickerView` n'a pas d'API pour s'ouvrir par le code. Sa vue, transparente, couvre la pastille et reçoit le toucher. Pour VoiceOver, l'action déclenche son bouton interne.

### 7. Démo

Le foyer de démo de l'app est celui d'Erki (`DemoHousehold.erki`) : Salon et Chambre, scènes « Chaleureux », « Jour », « Cinéma » au salon, « Chaleureux » et « Nuit » dans la chambre, prise du chargeur au salon. Les tests gardent le foyer à cinq pièces. Arguments de lancement en Debug :

- `-TotemDemoRooms 5` : la démo à cinq pièces ;
- `-TotemAgendaFormat day` ou `week` : le format de l'agenda ;
- `-TotemLightsMode 1` : le premier mode lancé au démarrage, pour la capture du mode marqué.

## Conséquences

- `HomeCardSlot` perd six cas ; la décision 021 est révisée (9 décembre 2026, Accueil v3).
- Réglages, Lumières : la section « Scènes sur l'accueil » disparaît au profit de « Modes de l'Accueil ». La sous-page « Pièces et scènes » devient « Pièces et plan ». `HueSettings.homeSceneIds` n'est plus lu ; à la lecture, la valeur enregistrée est ignorée sans erreur.
- `LampTile` (vue) est supprimée. `LampTileState` reste, c'est l'état d'une pièce.
