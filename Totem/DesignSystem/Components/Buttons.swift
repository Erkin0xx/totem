import SwiftUI

/// Bouton secondaire en verre clair (scènes, actions secondaires). Aplat translucide, jamais de flou.
struct SurfaceButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var fill: Color?
    var minHeight: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TotemFont.bodyBold)
            .foregroundStyle(theme.colors.text)
            .padding(.horizontal, 18)
            .frame(minWidth: 96, minHeight: minHeight)
            .glass(RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous),
                   role: .control, fill: fill, isPressed: configuration.isPressed)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
    }
}

/// Bouton principal : blanc plein, texte noir.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var minHeight: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TotemFont.bodyBold)
            .foregroundStyle(theme.colors.primaryText)
            .padding(.horizontal, 22)
            .frame(minWidth: 96, minHeight: minHeight)
            .background(theme.colors.primary.opacity(configuration.isPressed ? 0.85 : 1),
                        in: .rect(cornerRadius: theme.shape.controlRadius, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect(cornerRadius: theme.shape.controlRadius))
    }
}

/// Bouton rond à icône. Zone tactile d'au moins 60 pt même si le rond est plus petit.
struct RoundIconButton: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let label: String
    var diameter: CGFloat = 44
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(theme.colors.textMuted)
                .frame(width: diameter, height: diameter)
                .glass(Circle(), role: .control)
                .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Rond coloré avec icône (tuiles de lampe, pièces). `glows` ajoute le halo d'une lampe allumée.
struct IconCircle: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    var fill: Color
    var foreground: Color
    var diameter: CGFloat = 44
    var glows = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: diameter * 0.42, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: diameter, height: diameter)
            .background {
                Circle().fill(fill).halo(fill, isOn: glows)
            }
    }
}

/// Pastille de couleur : rond 36 dans 44, anneau quand elle est active.
struct ColorSwatch: View {
    @Environment(\.theme) private var theme
    let hex: String
    var isActive: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(hexString: hex) ?? .white)
                .frame(width: 36, height: 36)
                .padding(4)
                .overlay {
                    if isActive {
                        Circle().strokeBorder(theme.colors.primary, lineWidth: 2)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Couleur \(hex)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
