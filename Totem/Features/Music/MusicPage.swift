import SwiftUI

/// Page Musique : morceau en cours, volume, sortie AirPlay, pastille Geneva, playlists en affiches, mode cinéma.
struct MusicPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    @State private var message = TransientMessage()

    var body: some View {
        let music = services.music
        let airplay = services.airplay
        PageScaffold(title: "Musique", mode: music.mode) {
            GenevaStatusPill(visible: airplay.receiverVisible,
                             configured: services.settings.value.music.airplayReceiverName.nonEmptyTrimmed != nil)
        } content: {
            HStack(alignment: .top, spacing: theme.space.column) {
                // Toute la hauteur, jusqu'à la marge de la poignée comme les playlists : les deux colonnes finissent
                // à la même ligne.
                NowPlayingPanel(music: music)
                    .frame(width: 400)
                    .frame(maxHeight: .infinity)
                    .padding(.bottom, DockMetrics.handleClearance)
                VStack(alignment: .leading, spacing: theme.space.section) {
                    if services.modes.isActive(.cinema) {
                        CinemaBanner(message: message)
                    } else {
                        OutputCard(message: message)
                    }
                    if let text = message.text {
                        ErrorNote(message: text)
                    }
                    PlaylistPosters(music: music, message: message)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

private struct NowPlayingPanel: View {
    @Environment(\.theme) private var theme
    let music: any MusicService

    var body: some View {
        let item = music.nowPlaying
        Card {
            VStack(spacing: 16) {
                MusicArtwork(image: item?.artwork, seed: item?.title ?? "", colorHex: item?.colorHex, side: 240)
                VStack(spacing: 4) {
                    Text(item?.title ?? "Rien en lecture")
                        .font(TotemFont.sectionTitle)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                    Text(subtitle(item))
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .lineLimit(1)
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                TrackProgress(music: music)
                TransportControls(music: music, prominent: true)
                VolumeControl()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func subtitle(_ item: NowPlaying?) -> String {
        guard let item else { return music.health.message ?? "Touche une playlist pour lancer la musique." }
        return [item.artist, item.album].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Sortie audio et entrée du mode cinéma.
private struct OutputCard: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let message: TransientMessage
    @State private var isStarting = false

    var body: some View {
        Card(padding: 14) {
            HStack(spacing: 14) {
                AirPlayButton()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sortie audio")
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                    Text("Enceinte ou Mac, choisis avec AirPlay")
                        .font(TotemFont.caption)
                        .foregroundStyle(theme.colors.textMuted)
                }
                Spacer(minLength: 8)
                Button {
                    isStarting = true
                    Task {
                        defer { isStarting = false }
                        do {
                            try await services.house.activateMode(.cinema)
                        } catch {
                            message.show(error)
                        }
                    }
                } label: {
                    // Jamais sur deux lignes : c'est la description à gauche qui passe à la ligne.
                    Label("Mode cinéma", systemImage: "film")
                        .fixedSize()
                }
                .buttonStyle(SurfaceButtonStyle(fill: theme.colors.surface2, minHeight: theme.space.minTouch))
                .disabled(isStarting)
            }
        }
    }
}

/// Pendant le film : AirPlay en avant et « Fin du film ».
private struct CinemaBanner: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let message: TransientMessage
    @State private var isEnding = false

    var body: some View {
        Card {
            HStack(spacing: 18) {
                AirPlayButton(diameter: 76, fill: theme.colors.accent.opacity(0.25))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mode cinéma")
                        .font(TotemFont.sectionTitle)
                        .foregroundStyle(theme.colors.text)
                    Text("Touche AirPlay pour envoyer le son vers Geneva.")
                        .font(TotemFont.body)
                        .foregroundStyle(theme.colors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button {
                    isEnding = true
                    Task {
                        defer { isEnding = false }
                        do {
                            try await services.house.deactivateMode(.cinema)
                        } catch {
                            message.show(error)
                        }
                    }
                } label: {
                    Label("Fin du film", systemImage: "lightbulb.max")
                }
                .buttonStyle(PrimaryButtonStyle(minHeight: theme.space.minTouch))
                .disabled(isEnding)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: theme.shape.cardRadius)
                .strokeBorder(theme.colors.accent, lineWidth: 2)
        }
    }
}

private struct PlaylistPosters: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme
    let music: any MusicService
    let message: TransientMessage

    var body: some View {
        let playlists = FavoritePlaylists.displayed(music.playlists,
                                                    favoriteIds: services.settings.value.music.favoritePlaylistIds)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Playlists")
            if playlists.isEmpty {
                Text(music.authorization == .authorized ? "Aucune playlist dans Musique." : (music.health.message ?? ""))
                    .font(TotemFont.body)
                    .foregroundStyle(theme.colors.textMuted)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: theme.space.grid), count: 3),
                              spacing: theme.space.grid) {
                        ForEach(playlists) { playlist in
                            PlaylistPoster(playlist: playlist, music: music) {
                                do {
                                    try await music.playPlaylist(playlist.id)
                                } catch {
                                    message.show(error)
                                }
                            }
                        }
                    }
                }
                .contentMargins(.bottom, DockMetrics.handleClearance, for: .scrollContent)
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct PlaylistPoster: View {
    @Environment(\.theme) private var theme
    let playlist: Playlist
    let music: any MusicService
    let action: @MainActor () async -> Void
    @State private var artwork: UIImage?

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        GeometryReader { proxy in
                            MusicArtwork(image: artwork, seed: playlist.name, side: proxy.size.width, symbol: "music.note.list")
                        }
                    }
                VStack(alignment: .leading, spacing: 0) {
                    Text(playlist.name)
                        .font(TotemFont.tileName)
                        .foregroundStyle(theme.colors.text)
                        .lineLimit(1)
                    if let count = playlist.itemCount {
                        Text(count == 1 ? "1 titre" : "\(count) titres")
                            .font(TotemFont.caption)
                            .foregroundStyle(theme.colors.textMuted)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PosterButtonStyle())
        .accessibilityLabel("Lancer la playlist \(playlist.name)")
        .task(id: playlist.id) {
            artwork = await music.playlistArtwork(playlist.id, side: 360)
        }
    }
}

/// Pression d'une affiche : légèrement assombrie, instantanément, sans échelle ni animation (spécification, 5).
private struct PosterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
