import SwiftUI

extension EnvironmentValues {
    /// Vrai dans une grille qui fixe la hauteur des cartes (accueil) : la carte remplit son emplacement.
    @Entry var cardFillsHeight = false
}

/// Carte en verre : flou d'arrière-plan, liseré clair en haut, ombre douce. Une carte dans une carte devient un aplat.
/// Rayon 28 ; padding 20 pour une carte pleine, 16 pour une demi-carte.
struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.cardFillsHeight) private var fillsHeight
    var padding: CGFloat?
    /// Position du contenu quand la carte est plus haute que lui. Par défaut, une carte étirée par la grille de
    /// l'accueil centre son contenu en hauteur plutôt que de laisser un vide en bas.
    var alignment: Alignment?
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding ?? theme.space.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil,
                   alignment: alignment ?? (fillsHeight ? .leading : .topLeading))
            .glass(RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous))
    }
}

/// Carte cliquable : le voile de pression couvre toute la carte.
struct CardButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
        configuration.label
            .overlay {
                if configuration.isPressed {
                    shape.fill(theme.materials.pressedVeil).allowsHitTesting(false)
                }
            }
            .contentShape(shape)
    }
}

/// Titre de section : 22 semibold, badge et statut à droite.
struct SectionTitle<Trailing: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(TotemFont.title)
                .foregroundStyle(theme.colors.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: 28)
    }
}

extension SectionTitle where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        trailing = EmptyView()
    }
}

/// Légende de carte : 13 semibold, texte secondaire. Plus de capitales espacées : le picto tient lieu de titre.
struct CardLabel: View {
    @Environment(\.theme) private var theme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textMuted)
    }
}

/// Badge « Démo » affiché à côté des données factices.
struct DemoBadge: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Text("DÉMO")
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.textTertiary)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .overlay(Capsule().strokeBorder(theme.colors.textTertiary, lineWidth: 1))
            .accessibilityLabel("Données de démonstration")
    }
}

/// Affiche le badge seulement pour un service en démo.
struct DemoBadgeIfNeeded: View {
    let mode: ServiceMode

    var body: some View {
        if mode == .demo { DemoBadge() }
    }
}

/// Bloc de chargement statique (pas d'animation infinie sur l'A10).
struct Skeleton: View {
    @Environment(\.theme) private var theme
    var height: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: theme.shape.controlRadius)
            .fill(theme.colors.surface2)
            .frame(height: height)
            .accessibilityLabel("Chargement")
    }
}

/// Message d'erreur avec bouton « Réessayer ».
struct ErrorNote: View {
    @Environment(\.theme) private var theme
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(TotemFont.body)
                .foregroundStyle(theme.colors.textMuted)
            Spacer(minLength: 8)
            if let retry {
                Button("Réessayer", action: retry)
                    .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
            }
        }
    }
}

/// Bandeau d'alerte en haut de l'écran.
struct Banner: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let message: String
    var tint: Color?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(TotemFont.bodyBold)
                .lineLimit(1)
        }
        .foregroundStyle(tint ?? theme.colors.warning)
        .padding(.horizontal, 16)
        .frame(height: 40)
        .glass(Capsule(), role: .control, fill: theme.colors.elevated.opacity(0.92))
        .accessibilityElement(children: .combine)
    }
}
