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
                HStack(alignment: .top, spacing: 14) {
                    MusicArtwork(image: item?.artwork, seed: item?.title ?? "", colorHex: item?.colorHex, side: 76)
                    // Une ligne par texte : dans une colonne étroite, un titre sur deux lignes se coupait au milieu
                    // d'un mot. Le badge « Démo » passe dessous pour laisser la largeur au titre.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.title ?? "Rien en lecture")
                            .font(TotemFont.sectionTitle)
                            .foregroundStyle(theme.colors.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(item?.artist ?? music.health.message ?? "Lance une playlist depuis la page Musique.")
                            .font(TotemFont.body)
                            .foregroundStyle(theme.colors.textMuted)
                            .lineLimit(1)
                        DemoBadgeIfNeeded(mode: music.mode)
                            .padding(.top, 4)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                }
                TransportControls(music: music)
                VolumeControl(showsValue: false)
            }
        }
    }
}
