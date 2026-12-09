import SwiftUI

/// Volume général, curseur à la manière d'Apple (`VolumeSlider`). Sur l'iPad, le réglage passe par
/// `SystemVolumeBridge` ; si le contournement échoue, le curseur système s'affiche seul.
struct VolumeControl: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    @State private var draft: Double?
    @State private var gate = ThrottleGate(interval: 0.1)

    var body: some View {
        let music = services.music
        if music.drivesSystemVolume && SystemVolumeBridge.shared.isSliderAvailable == false {
            HStack(spacing: VolumeSliderMetrics.iconGap) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: VolumeSliderMetrics.iconSize, weight: .semibold))
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityHidden(true)
                SystemVolumeHost(visible: true, tint: theme.colors.primary)
                    .frame(height: VolumeSliderMetrics.touchHeight)
            }
            .frame(minHeight: VolumeSliderMetrics.touchHeight)
        } else {
            VolumeSlider(value: binding(music)) { value in
                music.setVolume(value)
                draft = nil
                gate.reset()
            }
            .background(alignment: .topLeading) {
                if music.drivesSystemVolume {
                    SystemVolumeHost().frame(width: 1, height: 1)
                }
            }
        }
    }

    /// Pendant le glissement, le curseur montre sa propre valeur et la commande part au plus tous les 100 ms ; le
    /// relâcher envoie la valeur finale.
    private func binding(_ music: any MusicService) -> Binding<Double> {
        Binding(
            get: { draft ?? music.volume },
            set: { value in
                draft = value
                if gate.shouldSend(at: services.environment.clock.now) {
                    music.setVolume(value)
                }
            }
        )
    }
}
