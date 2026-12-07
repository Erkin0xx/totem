import Foundation

@MainActor
@Observable
final class DemoMusicService: MusicService {
    struct Track {
        let title: String
        let artist: String
        let duration: TimeInterval
    }

    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let authorization = MusicAuthorization.authorized
    private(set) var isPlaying = true
    private(set) var trackIndex = 0
    let playlists = [
        Playlist(id: "demo-chill", name: "Dimanche matin", itemCount: 42),
        Playlist(id: "demo-jazz", name: "Jazz du soir", itemCount: 58),
        Playlist(id: "demo-cuisine", name: "En cuisine", itemCount: 31),
        Playlist(id: "demo-focus", name: "Concentration", itemCount: 77),
        Playlist(id: "demo-fete", name: "Apéro", itemCount: 64),
    ]

    let tracks = [
        Track(title: "Lumière bleue", artist: "Les Ondes", duration: 245),
        Track(title: "Sable et néons", artist: "Côte Est", duration: 212),
        Track(title: "Les toits à cinq heures", artist: "Garonne Club", duration: 301),
    ]

    private let clock: any AppClock
    private var startedAt: Date
    private var pausedPosition: TimeInterval = 42

    init(clock: any AppClock) {
        self.clock = clock
        startedAt = clock.now.addingTimeInterval(-42)
    }

    var nowPlaying: NowPlaying? {
        let track = tracks[trackIndex]
        return NowPlaying(title: track.title, artist: track.artist, album: "Démo", artwork: nil,
                          duration: track.duration, position: position)
    }

    private var position: TimeInterval {
        let track = tracks[trackIndex]
        let raw = isPlaying ? clock.now.timeIntervalSince(startedAt) : pausedPosition
        return raw.truncatingRemainder(dividingBy: track.duration)
    }

    func start() async {}
    func stop() {}
    func requestAuthorization() async {}

    func play() async {
        guard !isPlaying else { return }
        startedAt = clock.now.addingTimeInterval(-pausedPosition)
        isPlaying = true
    }

    func pause() async {
        guard isPlaying else { return }
        pausedPosition = position
        isPlaying = false
    }

    func next() async {
        trackIndex = (trackIndex + 1) % tracks.count
        restartTrack()
    }

    func previous() async {
        trackIndex = (trackIndex + tracks.count - 1) % tracks.count
        restartTrack()
    }

    func playPlaylist(_ id: Playlist.ID) async throws {
        guard playlists.contains(where: { $0.id == id }) else { throw MusicError.playlistNotFound }
        trackIndex = 0
        restartTrack()
        isPlaying = true
    }

    private func restartTrack() {
        startedAt = clock.now
        pausedPosition = 0
    }
}
