# 004 Pont Hue local : confiance, cadence et prise du chargeur

Date : 7 décembre 2026. Statut : adoptée.

## Contexte

Totem parle au pont Hue en CLIP v2 sur le réseau local, en HTTPS, avec le certificat auto-signé du pont. Le CDC (§5.1) demande une réaction en moins de 500 ms et « 1 commande par seconde par grouped_light ». L'iPad est alimenté par une prise connectée Hue.

## Décisions

1. **Confiance au premier usage.** À l'appairage, la connexion qui renvoie la clé fixe l'empreinte SHA-256 du certificat, rangée au trousseau avec la clé. Ensuite, toute empreinte différente ou absente est refusée et l'app affiche « certificat changé » (seulement sur une erreur TLS). `NSAllowsLocalNetworking` ouvre ATS au réseau local, rien de plus.
2. **Cadence** (`HueCadence`, `Core/Hue/HueCommandLane.swift`) :
   - lampes : une file, 100 ms entre deux départs ;
   - groupes et scènes : une file globale, 150 ms entre deux groupes différents (300 ms avant le lot Finition A, voir la révision en bas), au moins 1 s pour un même `grouped_light` ;
   - une commande en attente absorbe les suivantes du même groupe (fusion des patchs).
   Depuis le lot File Hue, lampes et groupes sont deux voies d'une même file, ordonnée par lampe (voir la dernière révision).
   C'est un écart assumé à la lettre du CDC : une file par groupe à 1 s laisserait partir plusieurs diffusions Zigbee en rafale, une file unique à 1 s rendait « Tout éteindre » lent (5 s pour 5 pièces) et ratait les 500 ms quand on touche deux pièces de suite.
3. **Seule la règle de charge bascule la prise du chargeur.** `isRoomOn` l'ignore ; allumer ou éteindre sa pièce passe lampe par lampe sans elle quand le groupe la basculerait ; « Tout éteindre » choisit le plan le plus court entre pièce par pièce et lampe par lampe (`HueOffPlan`). Seule l'automatisation de charge (CDC §5.5) pilote la prise, directement. Exception : le rappel d'une scène de sa pièce peut la basculer, et elle est aussitôt rétablie (voir la révision File Hue).
4. **Pas de relecture périodique.** Le flux SSE suffit ; il est relancé au retour au premier plan (relecture complète, flux ouvert avant la lecture pour ne rien perdre) et après 300 s de silence.

## Conséquences

- Toute nouvelle commande vers le pont passe par la file de `LiveHueService` et déclare les lampes qu'elle touche (révision File Hue).
- Le lot Automatisations pilote la prise du chargeur par son id de lampe, pas par une pièce.
- À vérifier sur le vrai pont : ATS, délai ressenti, cadence sans perte.

## Révision du 9 décembre (lot Finition A) : cadence par groupe, commandes remplacées

- La seconde d'écart s'applique à chaque `grouped_light` (CDC §5.1), pas à toutes les commandes de groupe ensemble : une même pièce attend 1 s entre deux départs et ses commandes en attente fusionnent. Entre deux groupes différents, l'écart global passe de 300 à 150 ms (`HueCadence.group`) : assez pour ne pas lâcher les diffusions Zigbee en rafale (point 2), assez court pour que deux pièces touchées coup sur coup partent toutes deux sous les 500 ms.
- « Tout allumer » choisit comme « Tout éteindre » le plan qui finit le plus tôt : une commande par pièce, ou lampe par lampe à 100 ms (`HueHomeRules.allOnPlan`, `HueOnPlan`). Une pièce sans groupe annoncé ou qui contient la prise du chargeur compte toujours lampe par lampe. Un seul message d'échec pour l'ensemble.
- Une commande de pièce ou une scène retire de la file des lampes les commandes encore en attente de ses lampes (`HueCommandLane.drop(keys:)`) : parties après elle, elles la défaisaient (pièce éteinte pendant que « Tout allumer » la rallumait lampe par lampe). Elles se terminent en « remplacée », sans message. Une scène redemandée pour la même pièce avant son départ remplace la précédente : seule la dernière part. Depuis le lot File Hue, une commande de pièce ne retire que ce qu'elle couvre entièrement (voir ci-dessous).
- « Tout éteindre » calcule son plan sur l'état affiché (optimiste), pour éteindre aussi une pièce dont l'allumage attend encore son tour.
- Limite connue (levée le jour même, lot File Hue, voir ci-dessous) : une commande de lampe qui suit une commande de pièce encore en attente part avant elle (file des lampes plus rapide), et la pièce la recouvre.

## Révision du 9 décembre (lot File Hue) : le dernier geste sur une pièce gagne

Règle : quel que soit le chemin (interrupteur ou curseur de pièce, scène, « Tout allumer », Plan, Bonne nuit, Cheminée), l'état final d'une lampe est celui du dernier geste qui la touche. Moyens, dans `HueCommandLane` et `LiveHueService` :

- **Une seule file à deux voies.** Les deux files deviennent deux voies d'une même file : lampes (100 ms) et groupes (150 ms, 1 s par `grouped_light`) gardent leur cadence, mais partagent l'ordre. Chaque commande déclare les lampes qu'elle touche (`Slot.scope`) : elle ne part jamais avant une commande plus ancienne qui touche une de ses lampes, et attend la réponse de celle-ci, au plus 1 s (`HueCadence.answer`), car deux requêtes en vol peuvent être traitées dans le désordre par le pont. Une commande de lampe arrivée après une commande de pièce en attente passe donc derrière elle.
- **Une fusion ne saute jamais un geste.** Une commande ne fusionne avec celle de même clé en attente que si rien de plus récent sur les mêmes lampes n'attend entre les deux ; sinon elle prend sa place au bout de la file. Conséquence : une commande de la prise ou un effet qui s'intercale empêche la fusion, et une pièce peut alors avoir deux commandes de groupe en attente, espacées d'une seconde.
- **Scène et pièce partagent la seconde du `grouped_light`** (`spacingKey`) : elles partent dans l'ordre des gestes, à au moins 1 s l'une de l'autre.
- **Ne retirer que ce qui est entièrement couvert.** Une scène règle toutes ses lampes : elle retire les commandes en attente de ses lampes et la commande en attente de sa pièce. Une commande de pièce ne retire une commande en attente (scène de la pièce, commande d'une de ses lampes) que si elle en efface tout l'effet : extinction, ou chaque champ repris (`LightPatch.covers`, couleur et température comptant pour un seul champ). Sinon rien n'est retiré et l'ordre fait le travail : une luminosité de pièce après une scène en attente s'applique sur la scène, une couleur de lampe en attente est gardée. Pour un geste isolé, une commande attend environ 2 s au plus avant de partir (sa seconde de groupe, puis la réponse d'une commande sur les mêmes lampes) ; des gestes alternés sur une même pièce peuvent enchaîner plusieurs secondes de groupe : c'est la fenêtre pendant laquelle elle peut être retirée. Les retirées se terminent en « remplacée », sans message, et l'état affiché revient à l'état réel.
- **La prise du chargeur n'est jamais retirée** par une commande de pièce ou une scène : sa commande vient de la règle de charge et ne doit pas se perdre. Elle reste ordonnée (la pièce part après elle), et le choix « groupe ou lampe par lampe » d'une pièce lit l'état affiché de la prise, pour qu'une commande de charge en attente ne soit pas défaite par le groupe. Une scène de sa pièce peut la basculer (le rappel règle toutes les lampes de la scène) : la prise reçoit alors, juste après la scène, l'état qu'elle avait avant, sauf si une commande de la règle de charge arrivée entre-temps attend déjà son tour.
- **Annulation et attentes bornées.** Annuler la tâche qui a lancé une commande ne la retire pas : elle part à son tour et l'appelant se termine à sa réponse. Aucune attente n'est sans fin : la plus ancienne commande de la file n'est jamais bloquée, chaque attente est bornée par la cadence et `HueCadence.answer`, et le flux d'événements ne passe pas par la file.
