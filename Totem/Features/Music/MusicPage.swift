import SwiftUI

/// Provisoire (socle) : playlists en affiches. Le lot Son ajoute volume, AirPlay, pastille Geneva et mode cinéma.
struct MusicPage: View {
    @Environment(AppServices.self) private var services
    @Environment(\.theme) private var theme

    var body: some View {
        let music = services.music
        PageScaffold(title: "Musique", mode: music.mode) {
            HStack(alignment: .top, spacing: theme.space.column) {
                HomeMusicCard()
                    .frame(width: HomeLayout.rightColumnWidth)
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Playlists")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        ForEach(music.playlists) { playlist in
                            Button {
                                Task { try? await music.playPlaylist(playlist.id) }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Image(systemName: "music.note.list")
                                        .font(.system(size: 28))
                                        .foregroundStyle(theme.colors.textMuted)
                                    Spacer()
                                    Text(playlist.name)
                                        .font(TotemFont.tileName)
                                        .foregroundStyle(theme.colors.text)
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                                .background(theme.colors.surface, in: .rect(cornerRadius: theme.shape.cardRadius))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
