# 029. Accueil v3

Date : 9 décembre 2026. Lot `lot2/accueil-v3`. Complète la décision 021 (révision du même jour) et remplace, pour l'accueil, les points de la décision 012 sur les cartes affichées.

## Contexte

Retour d'Erki sur l'accueil : trop de cartes, des tuiles de lampe qui ne disent pas assez vite ce qui est allumé, un agenda limité au jour alors qu'il regarde surtout la semaine, et une pastille air et pollen qui ne sert pas le soir. Il demande cinq changements et ne veut pas de réglage de mise en page : un seul gabarit, choisi et justifié ici.

## Décisions

### 1. Cartes de l'accueil

Restent : lampes, messages, agenda, musique, Soleil du matin (`today`), anniversaires (petite carte, seulement s'il y en a un dans les 7 jours), dates importantes, consommation, Waze. Quittent l'accueil : trajets, poubelles, sport, santé, sorties, coucher du soleil. Ils restent sur leurs pages ; les poubelles passent dans la pastille de contexte et dans l'agenda de la semaine. Les vues de ces cartes, qui ne servaient qu'à l'accueil, sont supprimées, comme la variante du soir de la carte Soleil ; leurs règles pures restent.

### 2. Gabarit

Un seul gabarit, sans réglage (`HomeGridFit.layout`, testé) :

- En-tête de 128 pt sur deux lignes : la date, puis l'horloge.
- Rangée 1 : les lampes dans l'emplacement large (1,35 part), puis deux colonnes (1 part chacune) où coulent les cartes. La rangée prend la hauteur de son contenu le plus haut, au plus la moitié de la zone : la carte des lampes n'est jamais étirée en demi-écran, et la rangée 2 reçoit le reste.
- Rangée 2, format Semaine : la bande des sept jours sur toute la largeur. Les messages montent alors dans la rangée 1, avant les autres cartes.
- Rangée 2, format Journée : la colonne principale (messages puis agenda du jour) et deux colonnes de cartes.

Pourquoi cette forme : la semaine n'est lisible qu'en largeur (sept colonnes d'environ 130 pt). Les lampes et les cartes courtes tiennent dans une rangée haute de 230 à 290 pt. La règle des cartes seules (décision 021, F2 point 8) ne vaut plus que dans la rangée 2. Dans la rangée 1, resserrée sur son contenu, une carte seule n'est étirée qu'à la hauteur de sa voisine : la petite carte des anniversaires reste visible.

**Repli automatique.** Le format Semaine n'est gardé que si la bande garde au moins 272 pt, de quoi afficher deux rendez-vous par jour. Il faut aussi qu'aucune carte prioritaire ne soit repliée : messages, ou carte datée du jour. Sinon, l'accueil repasse seul au format Journée (`HomeGridFit.keepsWeek`, testée). Sur l'iPad d'Erki, la rangée 1 ne dépasse jamais la moitié de la zone ; le repli vient donc surtout d'une carte prioritaire qui ne trouve pas de place.

Mise en œuvre : l'accueil émet les deux variantes de l'agenda. Le gabarit pose celle du format retenu et met l'autre hors de l'écran à gauche (`unused`). Elle n'y est pas dessinée (vue vide : souple, le gabarit ne la mesure jamais), sort de l'accessibilité et ne compte pas dans « N de plus ».

### 3. Lampes

- **Une ligne par pièce**, comme dans l'app Maison : rond de la couleur réelle des lampes, nom et état, curseur de luminosité de la pièce, interrupteur.
- **L'interrupteur** est un vrai `Toggle` dessiné comme celui d'iOS (`RoomSwitchStyle`), avec un rail de la couleur de la pièce. VoiceOver le lit comme un interrupteur, avec le nom de la pièce et son état affiché (« 52 % », « 3 sur 4 », « Injoignable »). Il dit où il veut aller (allumer ou éteindre) et l'état suit la réponse optimiste du service : un double toucher ne rallume pas ce qu'on vient d'éteindre.
- **Plus de pièce sélectionnée** : chaque curseur règle sa ligne.
- **Pas de « Tout éteindre » ni de « Tout allumer »** jusqu'à quatre pièces. Au-delà, un interrupteur général discret prend place en haut à droite de la carte, et les modes montent à côté de lui pour laisser une ligne de pièce de plus. Les pièces qui ne tiennent pas laissent la dernière ligne à « Autres pièces », qui ouvre le Plan : rien n'est coupé.
- **Deux modes**, « Chaleureux » et « Jour » par défaut, réglables dans Réglages, Lumières, Modes de l'Accueil. Défaut (`HomeModeRules.modes`, testée) : une scène dont le nom ressemble au mode (Chaleureux ou Chaleureuse ; Jour, Lumineux ou Lumineuse ; sans casse ni accents), prise d'abord dans les pièces de l'accueil, sinon les premières scènes. Jamais deux fois la même.
- **Un mode est une scène précise du pont**, pas « la scène de ce nom dans toutes les pièces ». C'est simple et prévisible ; si Erki veut un mode pour toute la maison, il crée une scène de zone dans l'app Hue. Point à revoir avec lui.
- **Mode en cours.** Le pont ne dit pas quelle scène est active. Totem retient le mode qu'il a lancé et attend que la file des commandes Hue ait passé la scène, quel que soit son retard derrière d'autres gestes. Si la scène échoue, la marque s'efface ; sinon l'état des lampes de la pièce est relevé 0,8 s plus tard (`HomeModeMark`). Une scène remplacée dans la file par un geste qui a tout éteint ne laisse pas de marque. Le mode reste marqué tant que la pièce est allumée et que ses lampes gardent cet état, à 5 % près. Un curseur, un interrupteur, l'app Hue ou une automatisation l'effacent. Un mode lancé ailleurs n'est pas marqué.
- **Le bouton « … » disparaît.** Les autres scènes sont à un appui long sur la carte (feuille de choix, action VoiceOver « Autres scènes ») ou sur la page Plan.
- **Les erreurs restent** : pont pas relié (carte dédiée), pièce injoignable (interrupteur grisé, « Injoignable »), commande en échec ou pont injoignable (ligne à la place des modes), prise du chargeur hors état et hors commandes.

### 4. Agenda en deux formats

Réglages, Agenda et travail, « Agenda sur l'accueil : Journée / Semaine ». Le format par défaut est Semaine (`CalendarSettings.homeFormat`).

- **Journée** : rendez-vous du jour avec leurs heures, puis ceux du lendemain matin, comme avant ; anniversaire du jour en tête. Le statut du jour est dans les mots d'Erki : Télétravail, RTT, Congé, Limoges. Les statuts posés en journée entière ne sont plus aussi une ligne.
- **Semaine** (`AgendaWeekRules`, testée) : sept colonnes à partir d'aujourd'hui. Chaque jour montre :
  - son nom court et son numéro ;
  - le ciel, le maximum et le minimum ;
  - son statut, par ordre de priorité : statut posé, puis férié, puis pont. Un pont est un jour ouvré entre un férié et un jour chômé ;
  - autant de rendez-vous que la hauteur de sa colonne en laisse, chacun compté à sa hauteur réelle (`WeekEventsLayout` et `AgendaWeekRules.fitEvents`, testée, sans plafond) : l'heure, puis le titre, sur deux lignes au plus ; sur une seule quand la bande ne tient pas deux rendez-vous à titre long (130 pt). Des hauteurs fixes (42 ou 62 pt par rendez-vous, 42 pt pour « N de plus ») laissaient un vide où un rendez-vous tenait. Un rendez-vous de plusieurs jours garde son heure le premier jour, « Jusqu'à » son heure de fin le dernier, « Journée » entre les deux. S'ils ne tiennent pas tous, « N de plus » prend la dernière place, jamais au-dessus d'une place où un rendez-vous tiendrait ;
  - des pictos discrets et neutres : un cadeau pour un anniversaire, une poubelle un jour de ramassage.

  Couleurs : le rail des rendez-vous est neutre (blanc atténué) ; la couleur du calendrier n'est qu'un petit point devant l'heure. Le vert du bac vert ne paraît plus nulle part sur l'accueil (poubelle neutre dans la colonne et dans la pastille de contexte) : il se confondait avec le vert des états, et l'écran n'a que deux couleurs sémantiques. La bande relit ses sept jours à chaque relecture de l'agenda (`CalendarService.revision`) et quand un événement du jour ou du lendemain change, pas seulement quand leur nombre change.

  Aujourd'hui a un fond clair, le week-end est atténué. Un toucher sur un jour ouvre la feuille des statuts, avec ce jour en tête et proposé pour la pose.

### 5. En-tête

- **Air et pollen** quittent l'accueil (page Météo).
- **Pastille de contexte**, la première règle qui s'applique (`HomeHeaderRules.context`, testée, horloge injectée) :
  1. bacs à sortir, la veille du ramassage ; un toucher les marque sortis ;
  2. rendez-vous qui commence dans moins d'une heure ;
  3. le soir (soirée et nuit du moment affiché, ou de 18 h à 4 h sans adaptation), ce qui compte le matin qui vient : son réveil, sinon son premier rendez-vous avant midi. Un jour de repos (RTT, congé, férié, d'après les règles des réveils de demain), seule l'heure du réveil se tait : le premier rendez-vous du matin reste (le dentiste un jour de RTT).

  **Écart assumé** : le réveil de demain est déjà sur la pastille d'action « Réveil », toujours visible. La règle 3 passe donc directement au rendez-vous (`wakeShownElsewhere`), pour ne pas écrire deux fois la même heure. La règle pure garde le cas du réveil, testé, si la pastille d'action disparaît un jour.
- **« N de plus »** remplace « +N » : le nombre seul ne disait pas de quoi.
- Toujours quatre pastilles d'information au plus : météo, pluie, contexte, « N de plus ».

### 6. Actions rapides

Réveil (« Demain 7:15 », l'heure seule avant 4 h, ou « Aucun réveil » ; ouvre Réveils de demain. Les autres réveils du même matin ne sont plus comptés en « +N » : VoiceOver les lit tous), AirPlay (ouvre directement le choix de sortie d'iOS) et QR Wi-Fi (ouvre le QR des invités par le même chemin que le dock). Ce sont des pastilles de 44 pt de haut, avec une zone de toucher de 60 pt.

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
- Réglages, Lumières : la section « Scènes sur l'accueil » disparaît au profit de « Modes de l'Accueil ». La sous-page « Pièces et scènes » devient « Pièces et plan ». `HueSettings.homeSceneIds` n'est plus écrit. Tant qu'aucun mode n'est réglé, ses deux premières scènes deviennent les modes, à la lecture (testé). « Automatique (X) » nomme la scène que prendrait la place sans son choix, et une scène supprimée du pont repasse en automatique : le sélecteur n'est jamais vide.
- `LampTile` (vue) est supprimée. `LampTileState` reste, c'est l'état d'une pièce.

## Révision « Agenda 5 jours + Musique » (9 décembre 2026)

Lot `lot2/agenda-musique`. Demande d'Erki, sur l'accueil au format Semaine : « plus 5 jours glissants (qu'on peut défiler pour les jours d'après) et à droite le widget de musique ». Remplace, pour le format Semaine, la bande des sept jours sur toute la largeur (point 2, rangée 2, et point 4).

### Bande des jours

- **Cinq jours visibles, aujourd'hui en premier**, toujours mis en avant par son fond clair. La bande défile à l'horizontale jusqu'à **quatorze jours** (`AgendaWeekRules.dayCount`, `visibleDayCount`, testés). Pourquoi quatorze : quel que soit le jour, la semaine suivante entière est dans la bande (un lundi, son dimanche est le quatorzième jour), et c'est l'horizon où Erki pose RTT, congés et télétravail. Au-delà, les prévisions s'arrêtent (10 jours depuis la décision 030, la ligne du ciel reste vide pour garder l'alignement) et la page Agenda prend le relais.
- **Défilement aimanté au jour** (`scrollTargetBehavior(.viewAligned(limitBehavior: .always))`, iOS 17), sans indicateur. Chaque colonne fait un cinquième de la bande (`containerRelativeFrame`). La bande est coupée au bord du contenu de la carte, pas au bord de la carte : avec des marges de défilement, le début de la sixième colonne paraissait dans la marge de droite.
- **Largeur des colonnes.** La bande fait 684 pt à côté de la musique. Colonnes espacées de 6 pt avec 6 pt de marge intérieure (8 et 8 avant) : le texte garde environ 114 pt de large, autant qu'à sept colonnes sur 984 pt. Les rendez-vous restent comptés à leur hauteur réelle à cette largeur (`WeekEventsLayout`, `fitEvents`), et les colonnes, plus hautes qu'avant, en montrent souvent un de plus.
- **Retour sur aujourd'hui** (`AgendaWeekRules.returnsToToday`, testée, horloge injectée) : après **une minute** sans activité (le plus récent du dernier toucher dans la fenêtre, que suit le retour à l'accueil, et du dernier déplacement de la bande : les actions VoiceOver et le défilement à trois doigts ne passent pas par un toucher), au changement de jour, et au retour automatique à l'accueil ou à l'arrivée d'un écran par-dessus (`onHomeReturnOrCover`). Une minute, plutôt que les 5 minutes du retour à l'accueil : le temps de lire les jours suivants ; la vue de repos d'un écran mural commence aujourd'hui. Le retour glisse en 0,35 s, sans mouvement avec « Réduire les animations ».
- **Conflit avec le balayage des pages.** Deux défilements horizontaux imbriqués : une fois la bande en butée, UIKit passe le glissement au défilement des pages, et l'accueil partait sur le Plan (vérifié au simulateur). `PagerSwipeLock` pose sur la bande un glissement de suivi, reconnu avec tous les autres gestes et sans annuler les touchers ; par son délégué (`shouldBeRequiredToFailBy`, plutôt que `require(toFail:)` qui s'ajouterait au glissement des pages à chaque reconstruction de la bande), le glissement des pages attend qu'il échoue, ce qui n'arrive pas tant que le doigt bouge sur la bande. Vérifié au simulateur par un test d'interface jetable (hors dépôt) : glisser sur la bande la fait défiler, même en butée, sans changer de page ; glisser ailleurs change de page ; c'est encore vrai après un aller et retour jusqu'à la dernière page (accueil reconstruit) ; un toucher sur un jour ouvre toujours son détail.
- **Verre.** La carte reste un seul panneau en verre ; les colonnes qui défilent ne sont pas du verre (aplat `control` pour aujourd'hui). Pendant le défilement, et 0,15 s après, la carte passe en aplat (`PagerMotion`, `flattensGlass`), comme les pages en mouvement : des colonnes qui glissent sur un flou le feraient recalculer à chaque image sur l'A10.
- **VoiceOver.** Chaque jour reste un bouton qui se lit en entier (date, aujourd'hui, ciel, statut, rendez-vous, anniversaires, bacs). Trois actions sur chaque jour : « Jours suivants », « Jours précédents » (cinq jours, bornés à la bande, `AgendaWeekRules.leadingDay`, testée) et « Revenir à aujourd'hui ». Le balayage à trois doigts du défilement reste celui d'iOS.
- **Badge Démo** : en bas de la colonne d'aujourd'hui, dans son fond clair, à côté des pictos ou au-dessus d'eux si la colonne est étroite. En bas à droite de la carte, il flottait seul sous une colonne souvent vide.
- **Anniversaires** : la bande lit tous ceux de ses quatorze jours (`BirthdayRules.upcoming(withinDays:)`, testée), pas les trois prochains de la carte Anniversaires : ceux de la deuxième semaine manquaient.

### Musique à droite de la bande

- **Place** (`HomeGridFit`, rôle `music`, testé) : rangée 2, à droite de la bande, à sa hauteur. Sa largeur est celle de la dernière colonne occupée de la rangée 1 et ses bords s'alignent sur elle : la grille reste juste. La nuit, la rangée 1 n'a que les lampes et une colonne (parts 1,35 et 1) : la musique prend 412 pt et la bande 556, colonnes d'environ 100 pt ; un titre trop long pour la ligne y est rétréci (jusqu'à 85 %) plutôt que coupé au milieu d'un mot. Sans deux colonnes occupées dans la rangée 1, rien à quoi s'aligner : largeur d'une colonne. Elle quitte les cartes qui coulent : elle n'apparaît pas deux fois, et la rangée 1 se resserre souvent (en démo, l'après-midi : rangée 1 à la hauteur des lampes, une date importante y gagne sa place). Elle compte dans les sept cartes.
- **Toujours là en format Semaine**, même aux moments où l'accueil ne la montrait pas (la nuit) : la rangée 2 garde sa forme. Ce n'est vrai que tant que la bande y est ; en format Journée, elle coule comme avant, et la nuit elle n'y est pas (`showsInDayFormat`). Si elle ne tient pas à la hauteur de la rangée, elle est repliée derrière « N de plus » et la bande prend toute la largeur ; elle ne fait jamais repasser l'accueil au format Journée.
- **Forme.** Sa hauteur idéale reste celle de la carte basse (pochette de 76 pt en ligne avec le titre) : c'est à cette hauteur que le gabarit la mesure. Posée plus haute, la pochette passe au-dessus du titre dès qu'elle peut faire au moins 88 pt (`HomeMusicRules.stackedArtworkSide`, testée), en haut à gauche, titre et artiste sur toute la largeur, comme le widget Musique. Sinon, titre en haut et commandes en bas, comme le module « À l'écoute » du centre de contrôle. Rien qui bouge au repos : pas de barre de progression sur l'accueil.
- **Sous-titre** : pendant une lecture, l'artiste, sinon l'album ; le texte de repli ne sert qu'au repos.
- **Repos** (`HomeMusicRules.idle`, testée) : rien dans la file de Musique. La carte garde sa forme : « Rien en lecture », un bouton principal qui lance la première playlist favorite (ou la première de la bibliothèque), à la place des commandes de lecture et à leur hauteur, avec le visuel de cette playlist ; sans playlist ou sans accès, « Ouvrir Musique ». Le morceau en pause reste affiché avec ses commandes : c'est la dernière source. Debug : `-TotemMusicIdle YES` lance la démo sans rien dans la file.
- **Format Journée** : inchangé, la musique y garde sa place parmi les cartes qui coulent.

### À vérifier sur l'iPad 6

- Fluidité du défilement de la bande (Instruments, Core Animation) et passage de l'aplat au verre à l'arrêt.
- Le geste au doigt réel sur la bande en butée et à côté (le test d'interface simule des glissements nets).
- VoiceOver : actions « Jours suivants » et « Jours précédents », défilement à trois doigts.
