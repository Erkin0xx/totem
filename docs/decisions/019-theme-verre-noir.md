# 019 Thème de base « verre noir » et point d'entrée par thème

Date : 8 décembre 2026. Statut : adoptée (lot D1 Socle verre).

## Contexte

Les décisions du 8 décembre font du « liquid glass noir » le thème de base (maquette Pont · Accueil, sans son rose ni son violet), retirent Maison claire de la liste des styles et demandent qu'un thème porte palette, typographie ET mise en page, chaque page passant par un point d'entrée par thème qui reçoit les mêmes données. L'iPad 6 (A10, 2 Go) impose un verre sobre : matériaux statiques, jamais animés ni empilés, et un repli en aplat translucide.

## Décisions

1. **`Theme` porte tout le style** : `colors` (palette), `typography` (`ThemeTypography`), `materials` (`ThemeMaterials` : intensité du flou, voile, aplats, liseré, ombre, halo), `backdrop` (fond), `layout` (`ThemeLayout`, identité de mise en page), `shape` et `space`. Un seul thème : `Theme.base`, nommé « Verre noir ». Son identifiant reste `maison` pour ne pas toucher aux réglages enregistrés.
2. **Palette neutre, pas d'accent de marque** : fond `#000000`, textes `#FFFFFF` et `#A1A1A8`, `accent` blanc (il remplace le bleu `#0A84FF` partout où il servait). `surface`, `surface2`, `surface3`, `track` et les tuiles deviennent des blancs translucides (8, 12, 20, 18 %), pour que tout ce qui est posé sur le fond laisse voir la texture. Nouveau `elevated` opaque (`#1C1C1E`) pour ce qui recouvre du contenu : popover d'une lampe, étiquettes sur la carte du trafic, bandeaux d'alerte. Positif, alerte et danger gardent les couleurs système sombres. La couleur vient des données : halo de la couleur réelle d'une lampe allumée (`IconCircle(glows:)`, accueil et plan), pochettes.
3. **Verre : un seul `Material` par carte** (`View.glass(_:role:)`). Rôle `panel` : `Card` de premier niveau, `.ultraThinMaterial` sous un voile blanc à 2 %, ombre `0 24 60` noire à 35 % portée par la forme seule. Une carte dans une carte voit `isInsideGlass` dans l'environnement et devient un aplat (jamais de verre dans du verre). Rôle `control` : boutons secondaires (`SurfaceButtonStyle`, `RoundIconButton`), pastilles (`InfoPill`, `Banner`), toujours en aplat translucide, même hors d'une carte : le nombre de flous d'une page égale son nombre de cartes. Tous ont le liseré : bordure blanche à 14 % qui monte à 30 % en haut. Bouton principal blanc plein, texte noir. Rayons : cartes 28, contrôles 18.
4. **Repli en aplat translucide** : réglage `style.flatGlass` (coupé par défaut, décodage tolérant). Il coupe le flou et l'ombre des cartes (aplat blanc à 8,5 %) ; le reste ne change pas. `Theme.resolve(StyleSettings)` l'applique ; Réglages, Style montre les deux rendus en aperçu et bascule tout de suite.
5. **Fond** : `ThemeBackdrop`, noir avec trois lueurs grises très douces et un grain fin (`BackdropTexture`). Image en niveaux de gris de 1024 x 768 calculée une fois hors du fil principal (environ 800 Ko), gardée en mémoire, agrandie en plein écran. Ni `Canvas`, ni dégradé recomposé à chaque image.
6. **Typographie** : `ThemeTypography.base` (SF Pro, chiffres tabulaires) porte l'échelle. `TotemFont` reste une façade sur la typographie de base, pour ne pas réécrire ses appels ni les `.font(.system(size:))` en dur dans ce lot. Un futur thème à typographie propre fera passer ses vues à `theme.typography` (remplacement mécanique de `TotemFont.x`), ou la façade deviendra dépendante du thème actif.
7. **Point d'entrée par thème** : `PagerView` affiche `ThemedPage(page:)` et `ScreenHost` affiche `ThemedScreen(screen:)`. Ces vues choisissent la mise en page selon `theme.layout` ; chaque mise en page reçoit les mêmes données (la page ou l'écran demandé, et `AppServices` dans l'environnement). `BaseLayout` rend les pages et écrans actuels. Ajouter un style = un `Theme` dans `Theme.all`, un cas dans `ThemeLayout` et sa vue dans les deux aiguillages ; une mise en page peut réutiliser les vues de base page par page. Services et modèles ignorent le thème.
8. **Maison claire retirée** de `Theme.all` ; un identifiant inconnu (dont `maison-claire`) retombe sur la base.

## Révision : application de la spécification « liquid glass noir »

Même date, même lot. Les points ci-dessous remplacent ce qui les contredit plus haut.

1. **Palette** : texte secondaire `#ADADB3`, nouveau tertiaire `#8E8E94` (heures de l'arc, « Démo »), séparateur blanc à 8 %, danger `#FF6961`. Tous AA sur la carte la plus claire (`#242427`), testé.
2. **Verre** : voile `#0E0E10` à 30 % sur `.ultraThinMaterial`, aplat `#1C1C1F` à 86 %, liseré en dégradé (24 % en haut, 10 %, 7 % en bas), ombre noire à 40 % `0 12 24`, voile pressé blanc à 8 % sans échelle ni animation. Les pastilles météo de l'en-tête deviennent des panneaux (un flou chacune, au plus quatre).
3. **Repli** : `style.glass` remplace `style.flatGlass` : Automatique, Dépoli, Aplat. L'ancien `true` se lit Aplat. Automatique passe en aplat si Réduire la transparence, le mode économie d'énergie ou un état thermique sérieux ou critique le demande (`GlassRules`, testé) ; `ThemeHost` suit ces trois signaux.
4. **Fond** : calculé à la taille native de l'écran (pixel pour pixel, sans interpolation), deux lueurs (derrière l'horloge, en bas à droite), vignette, grain triangulaire de plus ou moins 3 niveaux. Une image par taille d'écran, en cache.
5. **Typographie** : cinq tailles (64, 34, 22, 17, 13), semibold et medium. Les anciens noms de `TotemFont` retombent sur ces cinq tailles.
6. **Espacements** sur une base de 4 : marge d'écran 28, gouttière 16, remplissage de carte 20 (16 compact). Cible tactile 60 pt, plancher 44 pt pour les petits éléments listés dans la spécification.
7. **Accueil** : gabarit fixe sans défilement (`HomeGridLayout`, placement pur dans `HomeGridFit`, testé). En-tête de 96 pt (date, horloge, pastilles) ; rangée 1 : lampes dans l'emplacement large (1,35) et une colonne étroite (musique ou cartes du moment) ; rangée 2 : messages et agenda, puis deux colonnes où coulent les autres cartes. Une carte qui ne tient plus est repliée, jamais coupée. `HomeLayoutRules` ne change pas. Plus de fondu entre deux moments.
8. **Densité** : météo en pastilles (ciel, température, max et min ; pluie avec son heure de début ; air à partir de « Dégradé », pollen à partir de « Modéré »), carte Soleil avec arc (`SunArcRules`, testé), bacs en pictos de couleur, lampes en tuiles (`LampTile`) teintées de la couleur réelle. `RainOutlook` et `ArrivalDepartureRules.rainNote` donnent une heure (`Date`) au lieu d'un délai.

## Conséquences

- Les Réglages restent des listes système en mode sombre ; le verre concerne les pages et les écrans dédiés.
- Le flou est recalculé à chaque image pendant le balayage d'une page à l'autre, puisque les cartes bougent sur le fond fixe. C'est le coût principal sur l'A10 : à mesurer sur l'iPad 6 (Instruments, Core Animation), repli en aplat sinon.
- Les lots suivants (barre de navigation, accueil Pont, pictos, écrans plein écran) s'appuient sur `glass`, `ThemeBackdrop` et `BaseLayout` sans toucher aux services.
- En Debug, `-TotemPage <page>`, `-TotemScreen settings` et `-TotemSettingsSection <section>` ouvrent une page ou une section au lancement, pour les captures du simulateur.
