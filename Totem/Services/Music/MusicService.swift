import UIKit

@MainActor
protocol MusicService: TotemService {
    var authorization: MusicAuthorization { get }
    var nowPlaying: NowPlaying? { get }
    var isPlaying: Bool { get }
    var playlists: [Playlist] { get }
    /// Volume général, de 0 à 1.
    var volume: Double { get }
    /// Vrai si le volume réel de l'iPad est piloté (sinon volume simulé : démo, simulateur).
    var drivesSystemVolume: Bool { get }

    func start() async
    func stop()
    func requestAuthorization() async

    func play() async
    func pause() async
    func next() async
    func previous() async
    func playPlaylist(_ id: Playlist.ID) async throws
    func setVolume(_ value: Double)
    /// Pochette représentative d'une playlist, réduite à `side` points ; nil si absente.
    func playlistArtwork(_ id: Playlist.ID, side: CGFloat) async -> UIImage?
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

enum MusicError: LocalizedError, Equatable {
    case playlistNotFound
    case notAuthorized
    case nothingQueued

    var errorDescription: String? {
        switch self {
        case .playlistNotFound: "Playlist introuvable."
        case .notAuthorized: "Totem n'a pas accès à Musique. Autorise-le dans les Réglages de l'iPad."
        case .nothingQueued: "Rien à lire : choisis d'abord une playlist sur l'iPad."
        }
    }
}
