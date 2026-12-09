import SwiftUI

/// Carte titrée contenant une liste de lignes.
struct SportListCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                CardLabel(title)
                    .lineLimit(1)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                content
            }
        }
    }
}

/// Ligne de classement : position, nom, détail atténué, valeur à droite.
struct RankRow: View {
    @Environment(\.theme) private var theme
    let position: String
    let name: String
    let detail: String?
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            Text(position)
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: 26, alignment: .trailing)
            Text(name)
                .font(TotemFont.tileName)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .font(TotemFont.status)
                    .foregroundStyle(theme.colors.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(TotemFont.body.monospacedDigit())
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}

/// Pastille rouge fixe : pas d'animation infinie sur l'A10.
struct LiveDot: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Circle()
            .fill(theme.colors.danger)
            .frame(width: 10, height: 10)
            .accessibilityLabel("En direct")
    }
}

struct OutcomeBadge: View {
    @Environment(\.theme) private var theme
    let outcome: RugbyOutcome

    var body: some View {
        let tint: Color = switch outcome {
        case .win: theme.colors.positive
        case .loss: theme.colors.danger
        case .draw: theme.colors.textMuted
        }
        Text(outcome.letter)
            .font(TotemFont.captionBold)
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background(theme.colors.surface2, in: Circle())
            .accessibilityLabel(outcome == .win ? "Victoire" : (outcome == .loss ? "Défaite" : "Match nul"))
    }
}

/// Message discret à côté d'un titre de section (données anciennes, erreur).
struct StatusNote: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Label(text, systemImage: "wifi.slash")
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.warning)
            .lineLimit(1)
    }
}
