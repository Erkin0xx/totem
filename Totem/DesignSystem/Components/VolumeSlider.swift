import SwiftUI

/// Curseur de volume à la manière d'Apple (« À l'écoute » du centre de contrôle et de l'écran verrouillé d'iOS 17) :
/// petit haut-parleur à gauche, haut-parleur à ondes à droite, piste fine en capsule sans pastille, remplie de blanc.
///
/// On touche n'importe où sur la ligne, mais la valeur suit le doigt de façon relative (`SliderTracking`) : pas de saut
/// au point touché. Sous le doigt, la piste s'épaissit et les pictos s'éclaircissent, puis tout revient au relâcher.
/// Rien ne bouge au repos, la carte en verre dessous n'a rien à recalculer.
struct VolumeSlider: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// De 0 à 1. Écrite à chaque mouvement du doigt : au parent de limiter le débit des commandes.
    @Binding var value: Double
    var accessibilityLabel = "Volume"
    /// Valeur finale d'un geste qui l'a changée (relâché ou annulé), ou d'un pas VoiceOver. Le pas VoiceOver ne passe
    /// que par ici : au parent d'appliquer la valeur.
    var onCommit: (Double) -> Void = { _ in }

    /// Remis à faux par SwiftUI à la fin du geste comme à son annulation, où `onEnded` n'est pas appelé.
    @GestureState private var isTracking = false
    @State private var drag = SliderDrag()
    @State private var trackWidth: CGFloat = 0

    var body: some View {
        // Ligne de 44 pt dans la carte, zone de contact de `minTouch` : agrandie par le padding, puis rendue à la
        // mise en page par un padding négatif.
        let reach = max(0, (theme.space.minTouch - VolumeSliderMetrics.lineHeight) / 2)
        HStack(spacing: VolumeSliderMetrics.iconGap) {
            icon("speaker.fill")
            track
            icon("speaker.wave.3.fill")
        }
        .frame(height: VolumeSliderMetrics.lineHeight)
        .padding(.vertical, reach)
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .padding(.vertical, -reach)
        .opacity(isEnabled ? 1 : 0.4)
        .onChange(of: isTracking) { _, tracking in
            guard !tracking, let final = drag.finish(value: value) else { return }
            onCommit(final)
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(VolumeRules.percent(value))\u{202F}%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(VolumeRules.stepped(value, up: true))
            case .decrement: onCommit(VolumeRules.stepped(value, up: false))
            @unknown default: break
            }
        }
    }

    private var emphasis: Animation? {
        reduceMotion ? nil : .spring(duration: 0.25, bounce: 0)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: VolumeSliderMetrics.iconSize, weight: .semibold))
            .animation(emphasis) { content in
                content.foregroundStyle(isTracking ? theme.colors.text : theme.colors.textMuted)
            }
    }

    /// Le remplissage est un rectangle découpé par la capsule de la piste, comme chez Apple : bout gauche arrondi,
    /// bord droit franc qui suit le doigt, sans animation.
    private var track: some View {
        Capsule()
            .fill(theme.colors.track)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(theme.colors.text)
                    .frame(width: trackWidth * SliderTracking.clamped(value))
            }
            .clipShape(Capsule())
            .animation(emphasis) { content in
                content.frame(height: isTracking ? VolumeSliderMetrics.activeTrackHeight
                                                 : VolumeSliderMetrics.trackHeight)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                trackWidth = width
            }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTracking) { _, tracking, _ in
                tracking = true
            }
            .onChanged { gesture in
                if let next = drag.move(value: value, translation: gesture.translation.width, trackWidth: trackWidth) {
                    value = next
                }
            }
    }
}

/// Dimensions du curseur de volume.
enum VolumeSliderMetrics {
    /// Hauteur de la ligne dans la mise en page ; la zone de contact déborde jusqu'à `theme.space.minTouch`.
    static let lineHeight: CGFloat = 44
    static let trackHeight: CGFloat = 7
    /// Piste sous le doigt, un peu plus épaisse.
    static let activeTrackHeight: CGFloat = 12
    static let iconSize: CGFloat = 15
    static let iconGap: CGFloat = 12
}
