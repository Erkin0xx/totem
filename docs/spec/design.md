# Spec design (résumé de reference/web-spec)

Résumé de la maquette `docs/maquettes/01-maison-claire.{png,html}`, `src/app/globals.css`, `src/lib/theme/themes.ts`, composants `home/` et `ui/`, captures `docs/captures/`.

## 1. Mise en page de l'accueil (1024x768 pt)

Écarts : la maquette montre « Pièces » (4 pièces) et « Prochain bus » ; l'implémentation montre les lampes d'une pièce et une carte « À suivre ». Colonne droite : une carte musique pleine hauteur dans la maquette, coupée en « En cours » et « Lampe sélectionnée » dans l'implémentation. Police : système (SF), pas Inter.

**Grille** : marges 28, colonne gauche flexible (608), espace 20, colonne droite fixe 340.
- **Colonne gauche**, écart 18 :
  - En-tête aligné en bas : date 15 semibold atténuée (hauteur 22) ; heure 64 bold, interlettrage -2, chiffres tabulaires (environ 88 pt) ; à droite, pilules de 76 de haut espacées de 10 (météo, air, prochain événement), puis bouton rond Réglages de 44.
  - Lampes : titre de 28, écart 10, zone de 196 : 2 rangées de tuiles de 92, écart 12, 2 colonnes (3 au-delà de 4 lampes), défilement vertical.
  - Scènes : titre 28, rangée de 56 ; boutons de 96 minimum, « Tout éteindre » à droite.
  - À suivre : poussée en bas, titre 28, carte de 76 minimum.
- **Colonne droite**, écart 16 : carte « En cours » flexible (environ 460), pochette dans l'espace restant ; carte « Lampe sélectionnée » de 236.

Hiérarchie : heure 64 > valeurs de pilules 26 > titres de section et titre du morceau 20 > noms de tuiles 17 > reste 13 à 15.

Le CDC ajoute sur l'accueil : volume général, pluie dans l'heure, agenda du jour et de sa copine, anniversaires, bac à sortir, consommation de la veille. La mise en page Totem garde cette grille et répartit ces cartes ; l'heure et les valeurs clés restent lisibles à 2 m, cibles tactiles d'au moins 60 pt (CDC, plus strict que les 44 de la référence).

## 2. Jetons

| Jeton CSS | maison-sombre | maison-claire |
|---|---|---|
| `--bg` | #000000 | #F2F2F7 |
| `--surface` | #1C1C1E | #FFFFFF |
| `--surface-2` | #2C2C2E | #F2F2F7 |
| `--surface-3` | #3A3A3C | #E5E5EA |
| `--text` | #FFFFFF | #1C1C1E |
| `--text-muted` | #A1A1A8 | #6E6E73 |
| `--border` | blanc 8 % | noir 6 % |
| `--primary` | #FFFFFF | #1C1C1E |
| `--primary-text` | #000000 | #FFFFFF |
| `--accent` | #0A84FF | #007AFF |
| `--positive` | #30D158 | #1F7A35 |
| `--warning` | #FF9F0A | #B25000 |
| `--danger` | #FF453A | #D70015 |
| `--track` | #3A3A3C | #E5E5EA |
| `--tile-on` | #2C2C2E | #FFFFFF |
| `--tile-off` | #141416 | #E5E5EA |
| `--tile-off-icon` | #2C2C2E | #D1D1D6 |
| `--tile-off-text` | #A1A1A8 | #636366 |
| `--knob` | #FFFFFF | #FFFFFF |
| `--knob-shadow` | 0 1 4 noir 50 % | contour 0,5 noir 12 % + 0 2 5 noir 25 % |
| `--ink-dark` / `--ink-light` | #1C1C1E / #FFFFFF | idem |

Le style V1 « Maison » est le thème noir (`maison-sombre`). `maison-claire` sert de preuve que le système accepte un second style.

**Rayons** : carte 22, contrôle 16 ; ronds 44 et 56. **Espacements** : 28 (écran), 20 (colonnes, padding de carte), 18 (sections), 16, 14, 12 (grilles), 10, 8.

**Typographie** (SF, chiffres tabulaires sur heure, pilules, temps de lecture, volume, heures d'agenda) :

| Taille | Graisse | Usage |
|---|---|---|
| 64 | bold | Heure, interlettrage -2 |
| 28 | bold | Titre de page |
| 26 | semibold | Valeur de pilule |
| 20 | bold | Titre de section (interlettrage -0,5), titre du morceau |
| 17 | semibold | Nom de tuile |
| 16 | semibold | Titre d'événement |
| 15 | regular ou semibold | Corps, boutons |
| 14 | regular | Statuts |
| 13 | regular ou semibold | Légendes ; CardLabel semibold majuscules, interlettrage +0,33 |
| 11 | semibold | Badge, majuscules |

Couleurs des lampes = données, pas des jetons. Encre sombre si luminance WCAG > 0,3, sinon claire.

## 3. Composants

- **Tuile de lampe** (92 de haut, rayon carte) : pastille de 74 à gauche qui bascule, reste qui sélectionne. Allumée : fond `tile-on`, rond de 44 dans la couleur de la lampe (sans couleur : `primary` et `primary-text`), statut « 70 % » atténué. Éteinte : fond `tile-off`, rond `tile-off-icon`, « Éteinte » en `tile-off-text`. Injoignable : ampoule barrée, « Injoignable » en `warning`, bascule désactivée. Sélectionnée : contour intérieur 2 en `primary`. Appui : pastille à 0,9.
- **Pilule d'en-tête** : 76 de haut, 92 de large minimum, rayon contrôle, fond `surface`, marges 14 ; légende 13 semibold atténuée, valeur 26 semibold, détail 13 atténué ; variante « Réessayer ».
- **Carte** : fond `surface`, rayon 22, padding 20, ni bordure ni ombre.
- **Interrupteur** : rail 54x32 dans 60x44, bouton 28 avec `knob-shadow` ; allumé `positive`, éteint `track`, désactivé opacité 0,4.
- **Curseur** : zone 44, rail 8 (rayon 4), rempli `primary`, reste `track`, bouton 28 `knob` ; événement à chaque mouvement et « commit » au relâcher. Barre de progression 6, capsule.
- **Badge Démo** : capsule 20, bordure 1 `warning` 50 %, texte 11 semibold majuscules `warning`.
- **Note d'erreur** : message 15 atténué, bouton « Réessayer » 44, fond `surface-2`.
- **Squelette** : rayon contrôle, fond `surface-2`, statique de préférence.
- **Titres** : `SectionTitle` 28 de haut, 20 bold, badge et statut à droite ; `CardLabel` 13 semibold majuscules.
- **Boutons** : scène 56 de haut, fond `surface`, 15 semibold, appui 0,97 et `surface-2` ; principal fond `primary` ; rond 44 fond `surface`, icône 20 atténuée ; transport icônes 26, écart 28.
- **Pastille de couleur** : rond 36 dans 44, active : anneau 2 `primary` décalé de 2.
- **Réglages** : bouton retour en capsule, cartes de choix de style (bordure 2 `primary` et coche), points d'état 10 (orange Démo, vert Réel), liste séparée par `border`.

## 4. Structure SwiftUI recommandée

```swift
struct Theme: Identifiable, Sendable {
    let id: String              // "maison"
    let name, summary: String
    let colorScheme: ColorScheme
    let colors: ThemeColors     // jetons ci-dessus
    let type: ThemeTypography
    let shape: ThemeShape       // cardRadius 22, controlRadius 16
    let space: ThemeSpacing     // screen 28, column 20, section 18, grid 12, cardPadding 20, minTouch 60
    let shadow: ThemeShadows    // knob uniquement
}
extension EnvironmentValues { @Entry var theme: Theme = .maison }
@MainActor @Observable final class ThemeStore { var current: Theme } // id en UserDefaults
```

Les écrans ne lisent que `@Environment(\.theme)` et les composants partagés, jamais une couleur en dur. Dimensions de mise en page (340, 196, 92, 236) dans une struct `HomeLayout` à part. Ajouter un style = une instance de plus.

Composants à créer d'abord : `Card`, `SectionTitle`, `CardLabel`, `DemoBadge`, `TotemButtonStyle` (surface, primaire, rond), `InfoPill`, `TotemSwitch`, `TotemSlider` (dessiné, `DragGesture`, rappel de commit), `Skeleton`, `ErrorNote`, `IconCircle`, `ColorSwatch`, puis `LightTile`. Fonction pure `ink(for:)` dans `Core/`, testée.

## 5. Performance A10

- Aucun flou (`.ultraThinMaterial`, `.blur`) : il n'y en a pas dans le design.
- Une seule ombre, sur les boutons de curseur et d'interrupteur ; jamais sur un conteneur.
- Pas de `repeatForever` (squelettes, scènes en attente) : animation bornée ou statique.
- Une `TimelineView` par minute pour l'heure ; une par seconde seulement pour la barre de progression pendant la lecture.
- Opacité 0,4 sur un groupe : préférer des couleurs atténuées ou `.disabled`.
- Plus de 4 tuiles : `LazyVGrid`, contour en `strokeBorder`.
- Animations d'appui courtes (0,15 s), neutralisées si « Réduire les animations ».
- Pas de `GeometryReader` recalculé à chaque mouvement de curseur ; throttle vers le service.
- Écran LCD sRGB : couleurs en sRGB ; le noir pur n'économise rien, il sert le confort de nuit.
