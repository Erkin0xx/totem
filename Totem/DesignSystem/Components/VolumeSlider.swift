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
    /// Au relâcher et après chaque pas VoiceOver, avec la valeur finale.
    var onCommit: (Double) -> Void = { _ in }

    @State private var isTracking = false
    @State private var trackWidth: CGFloat = 0
    @State private var lastTranslation: CGFloat = 0

    var body: some View {
        HStack(spacing: VolumeSliderMetrics.iconGap) {
            icon("speaker.fill")
            track
            icon("speaker.wave.3.fill")
        }
        .frame(height: VolumeSliderMetrics.touchHeight)
        .contentShape(Rectangle())
        .gesture(drag)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(VolumeRules.percent(value))\u{202F}%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = VolumeRules.stepped(value, up: true)
            case .decrement: value = VolumeRules.stepped(value, up: false)
            @unknown default: return
            }
            onCommit(value)
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: VolumeSliderMetrics.iconSize, weight: .semibold))
            .foregroundStyle(isTracking ? theme.colors.text : theme.colors.textMuted)
    }

    /// Le remplissage est un rectangle découpé par la capsule de la piste, comme chez Apple : bout gauche arrondi,
    /// bord droit franc qui suit le doigt.
    private var track: some View {
        Capsule()
            .fill(theme.colors.track)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(theme.colors.text)
                    .frame(width: trackWidth * SliderTracking.clamped(value))
            }
            .clipShape(Capsule())
            .frame(height: isTracking ? VolumeSliderMetrics.activeTrackHeight : VolumeSliderMetrics.trackHeight)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                trackWidth = width
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if !isTracking {
                    lastTranslation = 0
                    setTracking(true)
                }
                let delta = gesture.translation.width - lastTranslation
                lastTranslation = gesture.translation.width
                let next = SliderTracking.value(value, moved: delta, trackWidth: trackWidth)
                if next != value { value = next }
            }
            .onEnded { _ in
                lastTranslation = 0
                setTracking(false)
                onCommit(value)
            }
    }

    private func setTracking(_ tracking: Bool) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0)) {
            isTracking = tracking
        }
    }
}

/// Dimensions du curseur de volume.
enum VolumeSliderMetrics {
    /// Zone tactile : toute la ligne, pictos compris.
    static let touchHeight: CGFloat = 44
    static let trackHeight: CGFloat = 7
    /// Piste sous le doigt, un peu plus épaisse.
    static let activeTrackHeight: CGFloat = 12
    static let iconSize: CGFloat = 15
    static let iconGap: CGFloat = 12
}
