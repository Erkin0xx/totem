import SwiftUI

/// Picto-titre d'une carte de l'accueil : 22 pt semibold, texte secondaire. Il remplace la légende texte
/// (spécification, densité) ; VoiceOver lit `label` comme titre de la carte.
struct CardSymbol: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let label: String

    init(_ systemImage: String, label: String) {
        self.systemImage = systemImage
        self.label = label
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(theme.colors.textMuted)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isHeader)
    }
}
