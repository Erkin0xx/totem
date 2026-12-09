import SwiftUI

/// Volume général : boutons - et +, curseur dessiné de Totem. Sur l'iPad, le réglage passe par
/// `SystemVolumeBridge` ; si le contournement échoue, le curseur système s'affiche seul.
struct VolumeControl: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    var showsValue = true
    var buttonFill: Color?

    @State private var draft: Double?
    @State private var gate = ThrottleGate(interval: 0.1)

    var body: some View {
        let music = services.music
        if music.drivesSystemVolume && SystemVolumeBridge.shared.isSliderAvailable == false {
            HStack(spacing: 12) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(theme.colors.textMuted)
                    .accessibilityHidden(true)
                SystemVolumeHost(visible: true, tint: theme.colors.primary)
                    .frame(height: 44)
            }
            .frame(minHeight: theme.space.minTouch)
        } else {
            HStack(spacing: 4) {
                stepButton(up: false, music: music)
                TotemSlider(value: binding(music), accessibilityLabel: "Volume général") { value in
                    music.setVolume(value)
                    draft = nil
                    gate.reset()
                }
                .padding(.horizontal, 4)
                stepButton(up: true, music: music)
                if showsValue {
                    Text("\(VolumeRules.percent(draft ?? music.volume))\u{202F}%")
                        .font(TotemFont.bodyBold.monospacedDigit())
                        .foregroundStyle(theme.colors.textMuted)
                        .frame(width: 52, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: theme.space.minTouch)
            .background(alignment: .topLeading) {
                if music.drivesSystemVolume {
                    SystemVolumeHost().frame(width: 1, height: 1)
                }
            }
        }
    }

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

    private func stepButton(up: Bool, music: any MusicService) -> some View {
        Button {
            music.setVolume(VolumeRules.stepped(music.volume, up: up))
        } label: {
            Image(systemName: up ? "plus" : "minus")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.colors.text)
                .frame(width: 44, height: 44)
                .background(buttonFill ?? theme.colors.surface2, in: Circle())
                .frame(width: theme.space.minTouch, height: theme.space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(up ? "Monter le volume" : "Baisser le volume")
    }
}
