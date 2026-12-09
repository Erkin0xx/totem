# 004 Pont Hue local : confiance, cadence et prise du chargeur

Date : 7 décembre 2026. Statut : adoptée.

## Contexte

Totem parle au pont Hue en CLIP v2 sur le réseau local, en HTTPS, avec le certificat auto-signé du pont. Le CDC (§5.1) demande une réaction en moins de 500 ms et « 1 commande par seconde par grouped_light ». L'iPad est alimenté par une prise connectée Hue.

## Décisions

1. **Confiance au premier usage.** À l'appairage, la connexion qui renvoie la clé fixe l'empreinte SHA-256 du certificat, rangée au trousseau avec la clé. Ensuite, toute empreinte différente ou absente est refusée et l'app affiche « certificat changé » (seulement sur une erreur TLS). `NSAllowsLocalNetworking` ouvre ATS au réseau local, rien de plus.
2. **Cadence** (`HueCadence`, `Core/Hue/HueCommandLane.swift`) :
   - lampes : une file, 100 ms entre deux départs ;
   - groupes et scènes : une file globale, 300 ms entre deux groupes différents (1 s depuis le lot Finition A, voir la révision en bas), au moins 1 s pour un même `grouped_light` ;
   - une commande en attente absorbe les suivantes du même groupe (fusion des patchs).
   C'est un écart assumé à la lettre du CDC : une file par groupe à 1 s laisserait partir plusieurs diffusions Zigbee en rafale, une file unique à 1 s rendait « Tout éteindre » lent (5 s pour 5 pièces) et ratait les 500 ms quand on touche deux pièces de suite.
3. **Seule la règle de charge bascule la prise du chargeur.** `isRoomOn` l'ignore ; allumer ou éteindre sa pièce passe lampe par lampe sans elle quand le groupe la basculerait ; « Tout éteindre » choisit le plan le plus court entre pièce par pièce et lampe par lampe (`HueOffPlan`). Seule l'automatisation de charge (CDC §5.5) pilote la prise, directement.
4. **Pas de relecture périodique.** Le flux SSE suffit ; il est relancé au retour au premier plan (relecture complète, flux ouvert avant la lecture pour ne rien perdre) et après 300 s de silence.

## Conséquences

- Toute nouvelle commande vers le pont passe par les files de `LiveHueService`.
- Le lot Automatisations pilote la prise du chargeur par son id de lampe, pas par une pièce.
- À vérifier sur le vrai pont : ATS, délai ressenti, cadence sans perte.

## Révision du 9 décembre (lot Finition A) : une commande de groupe par seconde

- La file des groupes et des scènes passe de 300 ms à 1 s entre deux groupes différents (`HueCadence.group`), la cadence que Hue conseille et que tenait la référence web : une commande de groupe part en diffusion Zigbee vers toutes les lampes, et « Tout allumer » sur cinq pièces en envoyait cinq en 1,2 s.
- Pour ne pas rendre « Tout allumer » lent, il choisit comme « Tout éteindre » le plan qui finit le plus tôt : une commande par pièce, ou lampe par lampe à 100 ms (`HueHomeRules.allOnPlan`, `HueOnPlan`, testés). Cinq pièces d'une ou deux lampes partent ainsi en moins d'une seconde. Les tuiles répondent toujours tout de suite par l'état optimiste ; seules les lampes réelles suivent à la cadence du pont.
- Conséquence : deux scènes touchées à moins d'une seconde d'écart attendent leur tour. À vérifier sur le vrai pont qu'aucune commande n'est perdue et que le délai reste acceptable.
