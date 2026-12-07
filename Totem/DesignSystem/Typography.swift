import SwiftUI

/// Échelle typographique (SF). Chiffres tabulaires sur les heures et les mesures.
enum TotemFont {
    static let clock = Font.system(size: 64, weight: .bold).monospacedDigit()
    static let pageTitle = Font.system(size: 28, weight: .bold)
    static let pillValue = Font.system(size: 26, weight: .semibold).monospacedDigit()
    static let sectionTitle = Font.system(size: 20, weight: .bold)
    static let tileName = Font.system(size: 17, weight: .semibold)
    static let eventTitle = Font.system(size: 16, weight: .semibold)
    static let body = Font.system(size: 15)
    static let bodyBold = Font.system(size: 15, weight: .semibold)
    static let status = Font.system(size: 14)
    static let caption = Font.system(size: 13)
    static let captionBold = Font.system(size: 13, weight: .semibold)
    static let badge = Font.system(size: 11, weight: .semibold)
}
