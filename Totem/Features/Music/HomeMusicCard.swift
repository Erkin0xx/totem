import SwiftUI

/// Musique de l'accueil : morceau en cours, transport et volume général. En format Semaine, la carte est à droite
/// de la bande des jours, à sa hauteur : la pochette grandit avec la place et passe au-dessus du titre quand elle
/// peut être assez grande (`HomeMusicRules.stackedArtworkSide`). Sa hauteur idéale reste celle de la carte basse,
/// pochette en ligne : le gabarit la mesure ainsi.
///
/// Au repos (rien dans la file de Musique), la carte garde sa forme : « Rien en lecture » et un bouton qui lance la
/// première playlist favorite, ou ouvre la page Musique.
struct HomeMusicCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var message = TransientMessage()

    /// Titre (22) et artiste (17) sur une ligne chacun, sous une pochette posée au-dessus.
    private static let stackedTextHeight: CGFloat = 52
    private static let spacing: CGFloat = 12

    var body: some View {
        let music = services.music
        let item = music.nowPlaying
        Card {
            VStack(alignment: .leading, spacing: Self.spacing) {
                Color.clear
                    .frame(minHeight: HomeMusicRules.inlineArtworkSide, maxHeight: .infinity)
                    .overlay {
                        GeometryReader { proxy in
                            header(item: item, music: music, size: proxy.size)
                        }
                    }
                    .accessibilityElement(children: .combine)
                if item == nil {
                    idleButton(music: music)
                } else {
                    TransportControls(music: music)
                }
                VolumeControl(showsValue: false)
            }
        }
    }

    @ViewBuilder
    private func header(item: NowPlaying?, music: any MusicService, size: CGSize) -> some View {
        let title = item?.title ?? "Rien en lecture"
        // Pendant une lecture, l'artiste ou l'album ; le texte de repli ne sert qu'au repos.
        let subtitle = item.map { $0.artist ?? $0.album ?? "" }
            ?? message.text ?? music.health.message ?? idleSubtitle(music: music)
        // Au repos, le visuel de repli prend les couleurs de la playlist proposée, comme son affiche de la page Musique.
        let idleName = item == nil ? idlePlaylistName(music: music) : nil
        let seed = item?.title ?? idleName ?? ""
        let symbol = idleName == nil ? "music.note" : "music.note.list"
        if let side = HomeMusicRules.stackedArtworkSide(width: size.width, height: size.height,
                                                        textHeight: Self.stackedTextHeight, spacing: Self.spacing) {
            // Pochette au-dessus, en haut à gauche, titre et artiste dessous sur toute la largeur, comme le widget
            // Musique.
            VStack(alignment: .leading, spacing: Self.spacing) {
                MusicArtwork(image: item?.artwork, seed: seed, colorHex: item?.colorHex, side: side,
                             symbol: symbol)
                VStack(alignment: .leading, spacing: 2) {
                    titleText(title)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        subtitleText(subtitle)
                        Spacer(minLength: 0)
                        DemoBadgeIfNeeded(mode: music.mode)
                    }
                }
                .frame(height: Self.stackedTextHeight, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            HStack(alignment: .top, spacing: 14) {
                MusicArtwork(image: item?.artwork, seed: seed, colorHex: item?.colorHex,
                             side: HomeMusicRules.inlineArtworkSide, symbol: symbol)
                // Une ligne par texte : dans une colonne étroite, un titre sur deux lignes se coupait au milieu
                // d'un mot. Le badge « Démo » passe dessous pour laisser la largeur au titre.
                VStack(alignment: .leading, spacing: 2) {
                    titleText(title)
                    subtitleText(subtitle)
                    DemoBadgeIfNeeded(mode: music.mode)
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            // En haut, comme le module « À l'écoute » du centre de contrôle : titre en haut, commandes en bas.
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func titleText(_ text: String) -> some View {
        Text(text)
            .font(TotemFont.sectionTitle)
            .foregroundStyle(theme.colors.text)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func subtitleText(_ text: String) -> some View {
        Text(text)
            .font(TotemFont.body)
            .foregroundStyle(theme.colors.textMuted)
            .lineLimit(1)
    }

    private func idle(music: any MusicService) -> HomeMusicRules.Idle {
        HomeMusicRules.idle(playlists: music.playlists,
                            favoriteIds: services.settings.value.music.favoritePlaylistIds,
                            authorization: music.authorization)
    }

    private func idlePlaylistName(music: any MusicService) -> String? {
        guard case .playlist(let playlist) = idle(music: music) else { return nil }
        return playlist.name
    }

    private func idleSubtitle(music: any MusicService) -> String {
        switch idle(music: music) {
        case .playlist: "Playlist favorite"
        case .openMusic: "Choisis une playlist"
        }
    }

    /// Bouton principal du repos, à la place des commandes de lecture : même hauteur, la carte ne saute pas.
    @ViewBuilder
    private func idleButton(music: any MusicService) -> some View {
        switch idle(music: music) {
        case .playlist(let playlist):
            Button {
                Task {
                    do {
                        try await music.playPlaylist(playlist.id)
                    } catch {
                        message.show(error)
                    }
                }
            } label: {
                Label(playlist.name, systemImage: "play.fill")
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityLabel("Lancer la playlist \(playlist.name)")
        case .openMusic:
            Button {
                services.router.page = .music
            } label: {
                Label("Ouvrir Musique", systemImage: "music.note")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SurfaceButtonStyle())
        }
    }
}
