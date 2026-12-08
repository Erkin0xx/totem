# 023 Écrans plein écran en verre noir

Date : 8 décembre 2026. Statut : adoptée (lot D6).

## Contexte

Décisions du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`, section 4) : garder la mise en page des maquettes Bonne nuit (U3), Énergie (U5), Courses (U7) et Placer les lampes (U12), restylées en liquid glass noir selon la spécification (section 4.3) et la décision 019. L'écran Invité (U4) revient au lot Profils.

## Décisions

1. **Composants communs** (`DesignSystem/Components/FullScreen.swift`) : `BackPill` (pastille de verre de 56 pt, chevron et nom de l'écran d'origine, zone de 60), `FullScreenHeader` (retour, titre centré, action), `FullScreenScaffold` (marges de 28, gouttière de 16), `PanelInset` (encart à 4 % dans un panneau, jamais un second verre), `TagCapsule`, `CheckCircle`.
2. **Bonne nuit** : titre en `displayLight`, heure, bouton principal « Écran sombre » à gauche ; à droite un seul panneau avec les étapes numérotées (rond gris à venir, rond blanc une fois faite, rond pointillé et tiret si passée, point d'exclamation en alerte en échec) et l'encart du lendemain (météo en picto et chiffres, bacs en ronds colorés, agenda sur une ligne coupée à une fin de mot). La routine reste lancée par l'activation du mode, comme avant : pas de bouton « Lancer la routine ». Le bouton retour arrête le mode et remet la page d'accueil (il remplace « Annuler » et « Terminer la nuit ») ; il ne touche pas à l'écran Invité que la fin de Bonne nuit remet. Le retour automatique à l'accueil ne ferme toujours pas l'écran.
3. **Énergie** : trois chiffres (consommation avec l'écart coloré, coût, puissance maximale), la courbe de la veille en barres blanches à 22 % avec la demi-heure la plus chargée en alerte (`EnergyDay.peakSlot`), la semaine précédente en pointillé, et un panneau de comparaison avec les remarques sur les données. Sans comparaison possible (semaine précédente absente ou incomplète), aucun signe de tendance : un sablier (`EnergyTrend.of` rend nil). Pas d'onglets Jour, Semaine, Mois ni de « part des lampes Hue » : Linky ne donne que la veille et rien ne mesure la consommation des lampes. Pas de données inventées.
4. **Courses** : nouvel écran `Screen.shopping` (priorité 1, comme Énergie), ouvert par le bouton d'agrandissement de la carte de la page Recettes. Il reprend la liste cochable (composants partagés avec la carte : `ShoppingRow`, `ShoppingAddRow`, `ShoppingListActions`, `ShoppingFeedback`), l'ajout à droite et les dernières recettes dont on peut ajouter les ingrédients. Le retour à l'accueil, le voile d'absence et les écrans prioritaires le ferment ; la page Recettes derrière lui ne le protège pas du retour. La colonne « Colis en cours » de la maquette est retirée : aucune source de suivi de colis dans Totem. Le retour s'appelle « Recettes », l'écran d'origine, comme « ‹ Plan » dans U12.
5. **Placer les lampes** : le mode placement reste dans la page Plan, en `PageScaffold`, au lieu d'un écran du routeur ou d'une feuille plein écran présentée depuis la page. Une seconde présentation plein écran depuis une page empêcherait le routeur d'afficher Bonne nuit ou Invité par-dessus, et `PageScaffold` suivra les marges de la barre de navigation du lot D3. Le plan dans un grand panneau, la liste des lampes du pont à droite (à placer d'abord, `LampPlacementRules`) ; un toucher pose la lampe si besoin, la sélectionne et la fait clignoter (`HueService.blink`). Ne clignotent ni la prise du chargeur, ni les appareils sans variateur ni couleur, ni les lampes injoignables (`LampPlacementRules.canBlink`, même règle que la cheminée) : basculer le relais d'une prise couperait l'appareil branché. Lampe en cours : sa couleur Hue même éteinte, anneau blanc, viseur pointillé blanc à 50 % arrêté aux bords du plan.
6. **Arguments Debug** : `-TotemScreen energy`, `shopping`, `goodNight` (active le mode) et `-TotemPlanPlacing YES`, pour les captures sans toucher le simulateur.

## Conséquences

- `AppRouter` gagne un cas ; `HomeReturnRules` et l'aiguillage `ThemedScreen` (dossier Shell) en tiennent compte. Ajouter un cas au milieu de `Screen` a fait passer une compilation incrémentale avec un ancien numéro de cas (test TV en échec) : un build propre l'a réglé.
- `SharingRules.shoppingDetail` ne sert plus qu'à VoiceOver ; l'affichage passe par `ShoppingListSummary.tags`.

## Mise à jour du 9 décembre (lot F1)

- **Libellé du retour** : `BackPill` nomme ce que l'on retrouve (« Accueil » pour Énergie et Bonne nuit, « Recettes » pour Courses et la cuisine, « Réglages » pour la cheminée ouverte depuis eux), et dit « Retour » quand cela dépend d'où l'écran a été ouvert : Réveils de demain (menu lune de toute page, ou Réglages), cheminée ouverte depuis la barre, Bonne nuit en mode Invité (la fin rend l'écran Invité). La cuisine perd son bouton « Fermer » au profit de la pastille.
- **Cheminée** : en-tête des écrans plein écran (retour qui éteint le feu, titre, heure en gris secondaire, état des lampes dessous) en couleurs du thème. Le retour y est en aplat (`flattensGlass`) : un verre posé sur le feu animé recalculerait son flou à chaque image.
- **Debug** : `-TotemScreen fireplace`, `-TotemScreen cooking` (recette la plus récente), `-TotemGuestWifiSSID <nom>` (réseau de démo s'il n'y en a pas) et `-TotemSettingsWifiQR YES` (QR en grand dans Réglages, Wi-Fi invités).

## Note du 9 décembre (lot R1)

- **`ScreenSwap.hostsPresentations`** (`HomeReturnRules.swift`) : tout écran qui gagne une feuille, une confirmation ou un QR en plein écran doit y passer à `true`, sinon Bonne nuit ou Invité le remplacent sans fermer ce qu'il présente, et la présentation reste par-dessus. Le `switch` n'a pas de `default` : un nouveau cas de `Screen` oblige à trancher. Aujourd'hui seuls les Réglages présentent eux-mêmes des vues.
