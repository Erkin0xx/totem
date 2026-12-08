# 020 Plus d'écran de veille : retour automatique à l'accueil

Date : 8 décembre 2026. Statut : adoptée (lot D2). Remplace la Veille du lot 7 (`docs/PLAN.md`, priorité entre écrans, point 6).

## Contexte

Décisions du 8 décembre (`docs/A-INTEGRER-2026-12-08.md`, section 4 et réponses d'Erki) : pas d'écran de veille, l'accueil reste affiché en permanence et sert de vue de repos, l'heure en haut à gauche. Après N minutes sans toucher, Totem revient à l'accueil et ferme tout (page, Réglages, Énergie, QR), sauf cuisine, minuteur qui sonne, Bonne nuit et Invité. Délai réglable, 5 min par défaut, « Jamais » possible. Seule la luminosité change : courbe `BrightnessCurve` et voile noir d'absence `BlackoutRule`, gardés tels quels.

## Décisions

1. **Veille supprimée** : `StandbyView`, `StandbyMonitor`, `StandbyRules`, `Screen.standby` et le bouton « Afficher la Veille maintenant ». Priorités des écrans : Bonne nuit (4) > Invité (3) > écrans ouverts à la main (1). Le voile noir ferme toujours les écrans de priorité inférieure à Invité.
2. **Règle pure** `HomeReturnRules` (`Automations/`), testée sans horloge réelle : retour quand l'inactivité atteint le délai, hors exceptions, une seule fois par période d'inactivité (`lastReturn` antérieur à la dernière interaction). 0 ou moins : jamais.
3. **Exceptions** : écran de cuisine, page Recettes affichée sans écran par-dessus (on lit une recette sans toucher l'écran), minuteur qui sonne, mode ou écran Bonne nuit, mode ou écran Invité, et cheminée. La cheminée n'était pas citée : c'est un écran d'ambiance qu'on regarde sans le toucher, déjà exclu de l'ancienne Veille. Les Réglages ouverts par-dessus la page Recettes ne la protègent pas.
4. **Le retour a lieu même déjà sur l'accueil** : `AppRouter.returnHome()` ferme l'écran dédié, ramène la page à l'accueil et incrémente `homeReturns`. Les feuilles et bulles ouvertes depuis une page (statut du jour, vie administrative, préréglages des minuteurs, réglage d'une lampe du plan et mode placement) se ferment par `.onHomeReturn`, car elles ne dépendent ni de la page ni de l'écran.
5. **`HomeReturnMonitor`** remplace le moniteur de la Veille, au même endroit (`AppServices.start`) : même boucle de 15 s, même `InteractionTracker` (touchers de la fenêtre et frappe au clavier). Pas d'interaction notée à la fermeture automatique : le voile d'absence garde son propre compte (`blackoutLiftedAt`).
6. **Migration douce du réglage** : `ScreensSettings.homeReturnAfterMinutes`, lu en repli sur l'ancienne clé `standbyAfterMinutes` (le délai de la Veille devient celui du retour), puis 5 min. La nouvelle clé l'emporte ; l'ancienne disparaît à la prochaine sauvegarde. Choix : Jamais, 1, 2, 5, 10, 15, 30, 60 min.
7. **Réglages** : section « Inactivité et Bonne nuit », réglage « Retour à l'accueil après ».

## Conséquences

- Plus aucun écran ne s'ouvre seul par inactivité : l'accueil doit se suffire comme vue de repos (heure, lot D3).
- La luminosité ne dépend que de la courbe et de l'absence ; aucune vue noire supplémentaire.
- Une nouvelle feuille ouverte depuis une page doit ajouter `.onHomeReturn` pour se fermer au retour.
- `docs/PLAN.md` parle encore de la Veille (lot 7, point 6, recette) ; le CDC du 8 décembre fait foi.
