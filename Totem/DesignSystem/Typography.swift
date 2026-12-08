import SwiftUI

/// Échelle typographique d'un thème. Chiffres tabulaires sur les heures et les mesures.
struct ThemeTypography: Sendable {
    var clock: Font
    var pageTitle: Font
    var pillValue: Font
    var sectionTitle: Font
    var tileName: Font
    var eventTitle: Font
    var body: Font
    var bodyBold: Font
    var status: Font
    var caption: Font
    var captionBold: Font
    var badge: Font

    /// SF Pro, comme le CDC le demande pour la base.
    static let base = ThemeTypography(
        clock: .system(size: 64, weight: .bold).monospacedDigit(),
        pageTitle: .system(size: 28, weight: .bold),
        pillValue: .system(size: 26, weight: .semibold).monospacedDigit(),
        sectionTitle: .system(size: 20, weight: .bold),
        tileName: .system(size: 17, weight: .semibold),
        eventTitle: .system(size: 16, weight: .semibold),
        body: .system(size: 15),
        bodyBold: .system(size: 15, weight: .semibold),
        status: .system(size: 14),
        caption: .system(size: 13),
        captionBold: .system(size: 13, weight: .semibold),
        badge: .system(size: 11, weight: .semibold)
    )
}

/// Façade sur la typographie du thème de base, gardée pour les appels existants.
/// Une vue qui doit suivre un futur thème à typographie propre lit `theme.typography` (voir décision 019).
enum TotemFont {
    static var clock: Font { ThemeTypography.base.clock }
    static var pageTitle: Font { ThemeTypography.base.pageTitle }
    static var pillValue: Font { ThemeTypography.base.pillValue }
    static var sectionTitle: Font { ThemeTypography.base.sectionTitle }
    static var tileName: Font { ThemeTypography.base.tileName }
    static var eventTitle: Font { ThemeTypography.base.eventTitle }
    static var body: Font { ThemeTypography.base.body }
    static var bodyBold: Font { ThemeTypography.base.bodyBold }
    static var status: Font { ThemeTypography.base.status }
    static var caption: Font { ThemeTypography.base.caption }
    static var captionBold: Font { ThemeTypography.base.captionBold }
    static var badge: Font { ThemeTypography.base.badge }
}
