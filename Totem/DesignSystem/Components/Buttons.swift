import SwiftUI

/// Bouton secondaire : aplat blanc à 10 % et bordure à 14 %, jamais un matériau (pas de verre dans le verre).
/// La pression change le remplissage instantanément, sans échelle ni animation.
struct SurfaceButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var fill: Color?
    var minHeight: CGFloat = 60

    func makeBody(configuration: Configuration) -> some View {
        let materials = theme.materials
        let background = !isEnabled ? Color.white.opacity(0.05)
            : configuration.isPressed ? materials.controlPressed : (fill ?? materials.control)
        configuration.label
            .font(TotemFont.bodyStrong)
            .foregroundStyle(isEnabled ? theme.colors.text : Color.white.opacity(0.35))
            .padding(.horizontal, 16)
            .frame(minWidth: 96, minHeight: minHeight)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(isEnabled ? 0.14 : 0.06), lineWidth: 1))
            .contentShape(Capsule())
    }
}

/// Bouton principal : blanc plein, texte noir, capsule. Un par carte, trois au plus par écran.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var minHeight: CGFloat = 60

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TotemFont.bodyStrong)
            .foregroundStyle(isEnabled ? theme.colors.primaryText : Color.white.opacity(0.40))
            .padding(.horizontal, 16)
            .frame(minWidth: 96, minHeight: minHeight)
            .background(PrimaryButtonStyle.fill(theme: theme, isPressed: configuration.isPressed, isEnabled: isEnabled),
                        in: Capsule())
            .contentShape(Capsule())
    }

    static func fill(theme: Theme, isPressed: Bool, isEnabled: Bool) -> Color {
        guard isEnabled else { return Color.white.opacity(0.16) }
        return isPressed ? Color(hex: 0xD1D1D6) : theme.colors.primary
    }
}

/// Libellé de bouton : texte et picto s'ils tiennent, sinon le texte seul, jamais tronqué.
struct FittingLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Label(title, systemImage: systemImage).fixedSize()
            Text(title).fixedSize()
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// Variante d'un bouton rond.
enum RoundButtonKind: Sendable {
    /// Blanc plein, picto noir : lecture, validation.
    case primary
    /// Aplat blanc à 10 % dans une carte : précédent, suivant, statut du jour.
    case secondary
    /// Posé sur le fond, hors carte : verre (modes, Wi-Fi, Réglages).
    case onBackground
}

/// Bouton rond à icône. Zone tactile de 60 pt même si le rond est plus petit.
struct RoundIconButton: View {
    @Environment(\.theme) private var theme
    let systemImage: String
    let label: String
    var kind: RoundButtonKind = .onBackground
    var diameter: CGFloat = 52
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .semibold))
        }
        .buttonStyle(RoundButtonStyle(kind: kind, diameter: diameter))
        .accessibilityLabel(label)
    }
}

struct RoundButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var kind: RoundButtonKind
    var diameter: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let icon: Color = switch kind {
        case .primary: isEnabled ? theme.colors.primaryText : Color.white.opacity(0.40)
        case .secondary, .onBackground: isEnabled ? theme.colors.text : Color.white.opacity(0.35)
        }
        configuration.label
            .foregroundStyle(icon)
            .frame(width: diameter, height: diameter)
            .background {
                switch kind {
                case .primary:
                    Circle().fill(PrimaryButtonStyle.fill(theme: theme, isPressed: pressed, isEnabled: isEnabled))
                case .secondary:
                    Circle()
                        .fill(pressed ? theme.materials.controlPressed : theme.materials.control)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                case .onBackground:
                    Color.clear.glass(Circle(), isPressed: pressed)
                }
            }
            .frame(minWidth: theme.space.minTouch, minHeight: theme.space.minTouch)
            .contentShape(Rectangle())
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
                .frame(minWidth: theme.space.minTouchFloor, minHeight: theme.space.minTouchFloor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Couleur \(hex)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
