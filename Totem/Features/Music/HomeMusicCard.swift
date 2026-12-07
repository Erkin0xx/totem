import SwiftUI

/// Provisoire (socle) : morceau en cours et commandes. Le lot Son ajoute le volume et la pochette.
struct HomeMusicCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let music = services.music
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CardLabel("En cours")
                    Spacer()
                    DemoBadgeIfNeeded(mode: music.mode)
                }
                RoundedRectangle(cornerRadius: theme.shape.controlRadius)
                    .fill(theme.colors.surface2)
                    .frame(height: 120)
                    .overlay(Image(systemName: "music.note").font(.system(size: 40)).foregroundStyle(theme.colors.textMuted))
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.nowPlaying?.title ?? "Rien en lecture")
                        .font(TotemFont.sectionTitle)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                    Text(music.nowPlaying?.artist ?? " ")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                }
                HStack(spacing: 28) {
                    Spacer()
                    transport("backward.fill", "Précédent") { await music.previous() }
                    transport(music.isPlaying ? "pause.fill" : "play.fill", music.isPlaying ? "Pause" : "Lecture") {
                        await (music.isPlaying ? music.pause() : music.play())
                    }
                    transport("forward.fill", "Suivant") { await music.next() }
                    Spacer()
                }
            }
        }
    }

    private func transport(_ symbol: String, _ label: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundStyle(theme.colors.text)
                .frame(width: 60, height: 60)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
