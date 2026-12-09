import SwiftUI

/// État d'une tuile de lampe (une pièce ou une lampe).
enum LampTileState: Hashable, Sendable {
    case on
    /// Une partie des lampes allumées.
    case partial(lit: Int, total: Int)
    case off
    case unreachable

    var isLit: Bool {
        switch self {
        case .on, .partial: true
        case .off, .unreachable: false
        }
    }
}

/// Tuile de lampe : l'état se lit à la couleur. Allumée, le fond prend la couleur réelle de la lampe à 22 %
/// (au-delà, le texte blanc perd son contraste sur les jaunes pâles), bordure à 45 %, rond plein avec halo.
///
/// Geste à la manière de l'app Maison : un toucher n'importe où sur la tuile allume ou éteint, et la désigne
/// pour le curseur de luminosité ; un appui long la désigne sans rien allumer ni éteindre, pour régler une
/// pièce déjà allumée. Erki ne voyait pas que seul le rond allumait : toute la tuile est désormais le bouton.
struct LampTile: View {
    /// Couleur d'une lampe blanche sans couleur (ambiance blanche).
    static let warmWhiteHex = "#FFF1DC"
    /// Durée d'appui qui choisit la tuile sans la basculer.
    static let selectPressDuration: Double = 0.45

    @Environment(\.theme) private var theme
    @Environment(\.allowedTones) private var allowedTones
    let name: String
    let state: LampTileState
    /// `#RRGGBB` de la lampe ; nil : blanc chaud.
    var colorHex: String?
    var brightness: Int?
    var isSelected = false
    var height: CGFloat = 64
    let toggle: () -> Void
    let select: () -> Void

    /// Le bouton se déclenche aussi au relâcher d'un appui long : ce relâcher-là ne doit pas basculer la pièce.
    /// Remis à faux au début de chaque appui (deux signaux, pour qu'aucun toucher ne soit avalé).
    @State private var pressSelected = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
        let hex = colorHex ?? Self.warmWhiteHex
        let tint = Color(hexString: hex) ?? Color(hex: 0xFFF1DC)
        Button(action: tap) {
            HStack(spacing: 0) {
                IconCircle(systemImage: symbol, fill: state.isLit ? tint : theme.materials.control,
                           foreground: iconColor(hex: hex), diameter: 40, glows: state.isLit)
                    .frame(width: height, height: height)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(TotemFont.body)
                        .foregroundStyle(state.isLit ? theme.colors.text : theme.colors.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    detail
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.trailing, theme.space.grid)
            }
            .contentShape(shape)
        }
        .buttonStyle(TileVeilStyle { pressSelected = false })
        .disabled(state == .unreachable)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: Self.selectPressDuration)
                .onChanged { _ in pressSelected = false }
                .onEnded { _ in
                    pressSelected = true
                    select()
                }
        )
        .frame(height: height)
        .background(state.isLit ? tint.opacity(0.22) : Color.white.opacity(0.04))
        .clipShape(shape)
        .overlay {
            if isSelected {
                shape.strokeBorder(theme.colors.primary, lineWidth: 2)
            } else {
                shape.strokeBorder(state.isLit ? tint.opacity(0.45) : Color.white.opacity(0.06), lineWidth: 1)
            }
        }
        .accessibilityLabel("\(name), \(spokenState)")
        .accessibilityHint(hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Régler la luminosité", select)
    }

    private var hint: String {
        switch state {
        case .on, .partial: "Toucher pour éteindre"
        case .off: "Toucher pour allumer"
        case .unreachable: ""
        }
    }

    private func tap() {
        guard !pressSelected else {
            pressSelected = false
            return
        }
        toggle()
    }

    private var symbol: String {
        switch state {
        case .on, .partial: "lightbulb.fill"
        case .off: "lightbulb"
        case .unreachable: "lightbulb.slash"
        }
    }

    private func iconColor(hex: String) -> Color {
        switch state {
        case .on, .partial: theme.ink(for: hex)
        case .off: theme.colors.textTertiary
        case .unreachable: theme.colors.color(.alert, allowed: allowedTones, neutral: theme.colors.textMuted)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch state {
        case .on:
            if let brightness {
                Text("\(brightness)\u{202F}%")
                    .font(TotemFont.caption.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
            }
        case .partial(let lit, let total):
            if total <= 4 {
                HStack(spacing: 4) {
                    ForEach(0..<total, id: \.self) { index in
                        Circle()
                            .fill(Color.white.opacity(index < lit ? 1 : 0.3))
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: 16)
            } else {
                Text("\(lit)/\(total)")
                    .font(TotemFont.caption.monospacedDigit())
                    .foregroundStyle(theme.colors.text)
            }
        case .off, .unreachable:
            EmptyView()
        }
    }

    private var spokenState: String {
        switch state {
        case .on: brightness.map { "allumée à \($0) %" } ?? "allumée"
        case .partial(let lit, let total): "\(lit) lampes allumées sur \(total)"
        case .off: "éteinte"
        case .unreachable: "injoignable"
        }
    }
}

/// Pression de la tuile : voile blanc à 8 %, instantané. Signale chaque nouvel appui.
private struct TileVeilStyle: ButtonStyle {
    let pressBegan: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.08) : Color.clear)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { pressBegan() }
            }
    }
}
