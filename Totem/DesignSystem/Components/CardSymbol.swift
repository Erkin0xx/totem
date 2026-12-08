import SwiftUI

/// Picto-titre d'une carte de l'accueil : 22 pt semibold, texte secondaire. Il remplace la légende texte
/// (spécification, densité) ; VoiceOver lit `label` en premier.
///
/// `isHeader` seulement pour une carte qui n'est pas un bouton : dans une carte-bouton, VoiceOver fusionne le
/// contenu en un seul élément, et le trait de titre s'y ajouterait au trait de bouton (« Titre, bouton »).
struct CardSymbol: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let label: String
    let isHeader: Bool

    init(_ systemImage: String, label: String, isHeader: Bool = true) {
        self.systemImage = systemImage
        self.label = label
        self.isHeader = isHeader
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(theme.colors.textMuted)
            .accessibilityLabel(label)
            .accessibilityAddTraits(isHeader ? .isHeader : [])
    }
}
