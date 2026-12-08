import SwiftUI

/// Bouton retour des écrans plein écran : pastille de verre de 56 pt, chevron et nom de ce que l'on retrouve
/// (« Accueil », « Recettes », « Réglages »), ou « Retour » quand cela dépend d'où l'écran a été ouvert : un
/// libellé ne doit jamais promettre l'accueil s'il rend une autre page. Zone tactile de 60 pt.
struct BackPill: View {
    static let back = "Retour"

    @Environment(\.theme) private var theme
    var title = "Accueil"
    /// Libellé VoiceOver quand le retour fait plus que revenir (Bonne nuit l'arrête).
    var accessibilityLabel: String?
    var action: () -> Void

    var body: some View {
        let shape = Capsule()
        Button(action: action) {
            HStack(spacing: theme.space.iconGap) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(TotemFont.body)
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(theme.colors.text)
            .padding(.horizontal, theme.space.cardPadding)
            .frame(height: 56)
            .glass(shape)
        }
        .buttonStyle(GlassPressStyle(shape: shape))
        .frame(minHeight: theme.space.minTouch)
        .contentShape(Rectangle())
        .accessibilityLabel(accessibilityLabel ?? (title == Self.back ? title : "Retour : \(title)"))
    }
}

/// En-tête d'un écran plein écran : retour à gauche, titre centré, action à droite. 60 pt de haut.
struct FullScreenHeader<Leading: View, Trailing: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: theme.space.grid) {
            leading
            Spacer(minLength: theme.space.grid)
            trailing
        }
        .frame(height: theme.space.minTouch)
        .overlay {
            Text(title)
                .font(TotemFont.title)
                .foregroundStyle(theme.colors.text)
                .lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
        }
    }
}

extension FullScreenHeader where Trailing == EmptyView {
    init(title: String, @ViewBuilder leading: () -> Leading) {
        self.title = title
        self.leading = leading()
        trailing = EmptyView()
    }
}

/// Marges des écrans plein écran sans barre de navigation : 28 sur les bords, gouttière de 16 sous l'en-tête.
struct FullScreenScaffold<Header: View, Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.gutter) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(theme.space.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Encart dans un panneau vitré : aplat blanc à 4 %, rayon 16, jamais un second verre.
struct PanelInset<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(theme.colors.tileOff,
                        in: RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous))
    }
}

/// Étiquette dans une liste (« recette », « par Léa ») : capsule blanche à 10 %, texte en légende.
struct TagCapsule: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(TotemFont.caption)
            .foregroundStyle(theme.colors.text)
            .lineLimit(1)
            .padding(.horizontal, theme.space.iconGap)
            .frame(height: 24)
            .background(theme.materials.control, in: Capsule())
    }
}

/// Case à cocher ronde : vide, liseré gris ; cochée, rond blanc et coche noire.
struct CheckCircle: View {
    @Environment(\.theme) private var theme
    let isOn: Bool
    var diameter: CGFloat = 28

    var body: some View {
        ZStack {
            if isOn {
                Circle().fill(theme.colors.primary)
                Image(systemName: "checkmark")
                    .font(.system(size: diameter * 0.5, weight: .semibold))
                    .foregroundStyle(theme.colors.primaryText)
            } else {
                Circle().strokeBorder(theme.colors.textMuted, lineWidth: 2)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}
