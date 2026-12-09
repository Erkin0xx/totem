import SwiftUI

/// Tuile cliquable posée dans une carte (recette de la liste, pont à poser, destination Waze) : aplat arrondi,
/// voile de pression instantané, sans échelle ni animation, comme `CardButtonStyle`. `isSelected` borde la tuile
/// de blanc. La forme entière reçoit le toucher.
struct TileButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var fill: Color?
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
        configuration.label
            .background(fill ?? theme.colors.surface2, in: shape)
            .overlay {
                if configuration.isPressed {
                    shape.fill(theme.materials.pressedVeil).allowsHitTesting(false)
                }
            }
            .overlay {
                if isSelected {
                    shape.strokeBorder(theme.colors.primary, lineWidth: 2)
                }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(shape)
    }
}
