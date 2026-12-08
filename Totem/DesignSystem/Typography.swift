import SwiftUI

/// Échelle typographique d'un thème : cinq tailles, deux graisses (semibold et medium), chiffres tabulaires.
///
/// À 264 ppi, 64 pt donnent une hauteur d'x d'environ 6,4 mm (lisible à 3 m), 34 pt environ 3,4 mm (2 m),
/// 17 pt environ 1,7 mm (à portée de main). Ce qui sert depuis l'autre bout de la pièce est en `value` ou `display`.
/// Au plus cinq tailles par écran et trois par carte.
struct ThemeTypography: Sendable {
    /// 64 : l'horloge.
    var display: Font
    /// 64 léger : titre de Bonne nuit et d'Invité.
    var displayLight: Font
    /// 34 : le chiffre lu à 3 m (température, kWh, minutes, score).
    var value: Font
    /// 22 : titre du morceau, titre d'un écran, nom de recette.
    var title: Font
    /// 17 : noms, unités, max et min, texte courant.
    var body: Font
    /// 17 semibold : texte des boutons.
    var bodyStrong: Font
    /// 13 : heures de l'arc solaire, pourcentage d'une tuile, « Démo ».
    var caption: Font

    /// Approche de l'horloge et des valeurs.
    var displayTracking: CGFloat
    var valueTracking: CGFloat

    /// SF Pro, comme le CDC le demande pour la base.
    static let base = ThemeTypography(
        display: .system(size: 64, weight: .semibold).monospacedDigit(),
        displayLight: .system(size: 64, weight: .light),
        value: .system(size: 34, weight: .semibold).monospacedDigit(),
        title: .system(size: 22, weight: .semibold),
        body: .system(size: 17, weight: .medium),
        bodyStrong: .system(size: 17, weight: .semibold),
        caption: .system(size: 13, weight: .semibold),
        displayTracking: -1.5,
        valueTracking: -0.5
    )
}

/// Façade sur la typographie du thème de base, gardée pour les appels existants (voir décision 019).
/// Les anciens noms retombent sur les cinq tailles : une vue qui en sort crée une sixième taille.
enum TotemFont {
    static var display: Font { ThemeTypography.base.display }
    static var displayLight: Font { ThemeTypography.base.displayLight }
    static var value: Font { ThemeTypography.base.value }
    static var title: Font { ThemeTypography.base.title }
    static var body: Font { ThemeTypography.base.body }
    static var bodyStrong: Font { ThemeTypography.base.bodyStrong }
    static var caption: Font { ThemeTypography.base.caption }

    static var clock: Font { display }
    static var pageTitle: Font { title }
    static var pillValue: Font { value }
    static var sectionTitle: Font { title }
    static var tileName: Font { body }
    static var eventTitle: Font { body }
    static var bodyBold: Font { bodyStrong }
    static var status: Font { caption }
    static var captionBold: Font { caption }
    static var badge: Font { caption }
}
