import SwiftUI

/// Colonne droite de l'accueil : morceau en cours, transport et volume général.
struct HomeMusicCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let music = services.music
        let item = music.nowPlaying
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    CardLabel("En cours")
                    Spacer()
                    DemoBadgeIfNeeded(mode: music.mode)
                }
                HStack(spacing: 14) {
                    MusicArtwork(image: item?.artwork, seed: item?.title ?? "", colorHex: item?.colorHex, side: 76)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.title ?? "Rien en lecture")
                            .font(TotemFont.sectionTitle)
                            .foregroundStyle(theme.colors.text)
                            .lineLimit(2)
                        Text(item?.artist ?? music.health.message ?? "Lance une playlist depuis la page Musique.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                }
                TransportControls(music: music)
                VolumeControl(showsValue: false)
            }
        }
    }
}
