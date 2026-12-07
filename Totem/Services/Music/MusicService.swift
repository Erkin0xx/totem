import Foundation

@MainActor
protocol MusicService: TotemService {
    var authorization: MusicAuthorization { get }
    var nowPlaying: NowPlaying? { get }
    var isPlaying: Bool { get }
    var playlists: [Playlist] { get }

    func start() async
    func stop()
    func requestAuthorization() async

    func play() async
    func pause() async
    func next() async
    func previous() async
    func playPlaylist(_ id: Playlist.ID) async throws
}

extension MusicService {
    func perform(_ action: MusicAction) async {
        switch action {
        case .play: await play()
        case .pause: await pause()
        case .next: await next()
        case .previous: await previous()
        }
    }
}

enum MusicError: LocalizedError {
    case playlistNotFound
    case notAuthorized

    var errorDescription: String? {
        switch self {
        case .playlistNotFound: "Playlist introuvable."
        case .notAuthorized: "Totem n'a pas accès à Musique. Autorise-le dans les Réglages de l'iPad."
        }
    }
}
