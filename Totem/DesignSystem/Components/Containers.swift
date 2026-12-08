import SwiftUI

/// Carte en verre : flou d'arrière-plan, liseré clair en haut, ombre douce. Une carte dans une carte devient un aplat.
struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding ?? theme.space.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous))
    }
}

/// Titre de section : 20 bold, badge et statut à droite.
struct SectionTitle<Trailing: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(TotemFont.sectionTitle)
                .tracking(-0.5)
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

/// Légende de carte : 13 semibold majuscules, atténuée.
struct CardLabel: View {
    @Environment(\.theme) private var theme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(TotemFont.captionBold)
            .tracking(0.33)
            .foregroundStyle(theme.colors.textMuted)
    }
}

/// Badge « Démo » affiché à côté des données factices.
struct DemoBadge: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Text("DÉMO")
            .font(TotemFont.badge)
            .foregroundStyle(theme.colors.warning)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .overlay(Capsule().strokeBorder(theme.colors.warning.opacity(0.5), lineWidth: 1))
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
