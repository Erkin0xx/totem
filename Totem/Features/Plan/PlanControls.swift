import SwiftUI

/// Affichage de la page Plan : les pièces (vue principale) ou le plan dessiné.
enum PlanPageView: String, CaseIterable, Sendable {
    case rooms, plan

    var title: String {
        switch self {
        case .rooms: "Pièces"
        case .plan: "Plan"
        }
    }

    var symbol: String {
        switch self {
        case .rooms: "square.grid.2x2"
        case .plan: "map"
        }
    }
}

/// Sélecteur à deux segments, en aplat : jamais de verre dans l'en-tête de page.
struct PlanViewPicker: View {
    @Environment(\.theme) private var theme
    @Binding var selection: PlanPageView

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlanPageView.allCases, id: \.self) { view in
                let isSelected = selection == view
                Button { selection = view } label: {
                    Label(view.title, systemImage: view.symbol)
                        .font(TotemFont.bodyStrong)
                        .foregroundStyle(isSelected ? theme.colors.text : theme.colors.textMuted)
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .frame(maxHeight: .infinity)
                        .background {
                            if isSelected { Capsule().fill(theme.materials.controlPressed) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(height: theme.space.minTouch)
        .background(theme.materials.control, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Affichage")
    }
}

/// Grand curseur vertical de luminosité, à la manière du centre de contrôle : le remplissage monte du bas, de la
/// couleur réelle de la pièce, et tout en bas la pièce s'éteint. Le suivi est relatif (un toucher seul ne change
/// rien) et l'axe est décidé une fois pour le geste (`VerticalSliderDrag`, `VerticalSliderGesture`) : un balayage de
/// page parti du curseur ne le touche pas. Les valeurs passent par le même throttle que les curseurs de l'accueil
/// (`ThrottledSender`, 250 ms), la dernière au relâcher ou à l'annulation du geste.
struct RoomBrightnessSlider: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    /// 0 : pièce éteinte ; 1 à 100 sinon (`PlanRules.sliderLevel`).
    let level: Int
    let tintHex: String
    let roomName: String
    /// Niveau voulu, de 0 (éteindre) à 100.
    let send: @MainActor (Int) -> Void

    /// Position sous le doigt, de 0 à 1 ; nil hors geste.
    @State private var draft: Double?
    @State private var drag = VerticalSliderDrag()
    @State private var sender = ThrottledSender()
    @State private var trackHeight: CGFloat = 0

    static let iconInset: CGFloat = 22
    static let iconSize: CGFloat = 26

    var body: some View {
        let shown = draft.map(PlanRules.level) ?? level
        let tint = Color(hexString: tintHex) ?? theme.colors.primary
        let shape = RoundedRectangle(cornerRadius: theme.shape.cardRadius - 4, style: .continuous)
        let filled = trackHeight * CGFloat(shown) / 100
        // Le picto passe à l'encre de la couleur quand le remplissage le couvre.
        let coversIcon = filled >= Self.iconInset + Self.iconSize
        ZStack(alignment: .bottom) {
            Rectangle().fill(theme.colors.track)
            Rectangle().fill(tint).frame(height: filled)
            Image(systemName: shown == 0 ? "sun.min" : "sun.max.fill")
                .font(.system(size: Self.iconSize, weight: .semibold))
                .foregroundStyle(coversIcon ? theme.ink(for: tintHex) : theme.colors.textMuted)
                .padding(.bottom, Self.iconInset)
        }
        .clipShape(shape)
        .contentShape(shape)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trackHeight = $0 }
        .overlay {
            VerticalSliderGesture(onChanged: moved, onEnded: ended)
                .allowsHitTesting(isEnabled)
        }
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel("Luminosité de \(roomName)")
        .accessibilityValue(shown == 0 ? "Éteinte" : "\(shown)\u{202F}%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: send(min(100, max(1, level) + 10))
            // Éteinte, rien à baisser : on n'allume pas une pièce en voulant l'assombrir.
            case .decrement: if level > 1 { send(max(1, level - 10)) }
            @unknown default: break
            }
        }
    }

    private func moved(_ translation: CGSize) {
        let current = draft ?? Double(level) / 100
        guard let next = drag.move(value: current, translation: translation, trackHeight: trackHeight) else { return }
        draft = next
        sender.call(PlanRules.level(next), clock: services.environment.clock, send: send)
    }

    private func ended() {
        if let final = drag.finish(value: draft ?? Double(level) / 100) {
            sender.call(PlanRules.level(final), clock: services.environment.clock, send: send)
            sender.flush()
        }
        draft = nil
    }
}

/// Bouton de scène d'une pièce : aplat de contrôle, blanc plein quand la scène est en cours (comme les modes de
/// l'accueil). Sa hauteur suit la place que lui laisse la carte.
struct PlanSceneButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let isActive: Bool
    var minHeight: CGFloat = 56
    var padding: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.pillRadius, style: .continuous)
        let pressed = configuration.isPressed
        let fill: Color = isActive ? PrimaryButtonStyle.fill(theme: theme, isPressed: pressed, isEnabled: isEnabled)
            : (pressed ? theme.materials.controlPressed : theme.materials.control)
        configuration.label
            .font(TotemFont.bodyStrong)
            .foregroundStyle(isActive ? theme.colors.primaryText : theme.colors.text)
            .padding(.horizontal, padding)
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .leading)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(isActive ? 0 : 0.10), lineWidth: 1))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
    }
}
