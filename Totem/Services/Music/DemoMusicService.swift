import UIKit

/// Lecteur factice : trois morceaux qui s'enchaînent en boucle au rythme de l'horloge, volume simulé. `startsIdle` :
/// rien dans la file au départ (carte Musique de l'accueil au repos), jusqu'à une lecture ou une playlist lancée.
@MainActor
@Observable
final class DemoMusicService: MusicService {
    struct Track {
        let title: String
        let artist: String
        let duration: TimeInterval
        let colorHex: String
    }

    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let authorization = MusicAuthorization.authorized
    let drivesSystemVolume = false
    private(set) var isPlaying = true
    private(set) var volume = 0.42
    let playlists = [
        Playlist(id: "demo-chill", name: "Dimanche matin", itemCount: 42),
        Playlist(id: "demo-jazz", name: "Jazz du soir", itemCount: 58),
        Playlist(id: "demo-cuisine", name: "En cuisine", itemCount: 31),
        Playlist(id: "demo-focus", name: "Concentration", itemCount: 77),
        Playlist(id: "demo-fete", name: "Apéro", itemCount: 64),
    ]

    let tracks = [
        Track(title: "Lumière bleue", artist: "Les Ondes", duration: 245, colorHex: "#3B6FD9"),
        Track(title: "Sable et néons", artist: "Côte Est", duration: 212, colorHex: "#D9823B"),
        Track(title: "Les toits à cinq heures", artist: "Garonne Club", duration: 301, colorHex: "#B5476B"),
    ]

    private let clock: any AppClock
    /// Morceau au début duquel `startedAt` (lecture) ou `pausedElapsed` (pause) se rapportent.
    private var baseIndex = 0
    private var startedAt: Date
    private var pausedElapsed: TimeInterval = 42
    /// Morceau en cours, tenu à jour par `advanceTask` : `current` dépend de l'horloge, que SwiftUI n'observe pas.
    private(set) var trackIndex = 0
    @ObservationIgnored private var advanceTask: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false
    private var isIdle: Bool

    init(clock: any AppClock, startsIdle: Bool = false) {
        self.clock = clock
        startedAt = clock.now.addingTimeInterval(-42)
        isIdle = startsIdle
        isPlaying = !startsIdle
    }

    var nowPlaying: NowPlaying? {
        _ = trackIndex
        guard !isIdle else { return nil }
        let (index, position) = current
        let track = tracks[index]
        return NowPlaying(title: track.title, artist: track.artist, album: "Démo", artwork: nil,
                          duration: track.duration, position: position, colorHex: track.colorHex)
    }

    /// Morceau et position, en enchaînant les morceaux quand l'un se termine.
    private var current: (index: Int, position: TimeInterval) {
        let elapsed = isPlaying ? clock.now.timeIntervalSince(startedAt) : pausedElapsed
        let cycle = tracks.reduce(0) { $0 + $1.duration }
        var remaining = max(0, elapsed).truncatingRemainder(dividingBy: cycle)
        var index = baseIndex
        while remaining >= tracks[index].duration {
            remaining -= tracks[index].duration
            index = (index + 1) % tracks.count
        }
        return (index, remaining)
    }

    func start() async {
        isStarted = true
        followTracks()
    }

    func stop() {
        isStarted = false
        advanceTask?.cancel()
        advanceTask = nil
    }
    func requestAuthorization() async {}

    func play() async {
        guard !isPlaying else { return }
        isIdle = false
        startedAt = clock.now.addingTimeInterval(-pausedElapsed)
        isPlaying = true
        followTracks()
    }

    func pause() async {
        guard isPlaying else { return }
        let (index, position) = current
        baseIndex = index
        pausedElapsed = position
        trackIndex = index
        isPlaying = false
        advanceTask?.cancel()
    }

    func next() async {
        restart(at: (current.index + 1) % tracks.count)
    }

    func previous() async {
        restart(at: (current.index + tracks.count - 1) % tracks.count)
    }

    func playPlaylist(_ id: Playlist.ID) async throws {
        guard playlists.contains(where: { $0.id == id }) else { throw MusicError.playlistNotFound }
        isIdle = false
        isPlaying = true
        restart(at: 0)
    }

    func setVolume(_ value: Double) {
        volume = VolumeRules.clamped(value)
    }

    func playlistArtwork(_ id: Playlist.ID, side: CGFloat) async -> UIImage? { nil }

    private func restart(at index: Int) {
        baseIndex = index
        startedAt = clock.now
        pausedElapsed = 0
        trackIndex = index
        followTracks()
    }

    /// Attend la fin du morceau en cours puis publie le suivant, tant que la lecture continue.
    private func followTracks() {
        advanceTask?.cancel()
        guard isStarted, isPlaying else { return }
        advanceTask = Task { [weak self, clock] in
            while !Task.isCancelled {
                guard let remaining = self?.publishCurrentTrack() else { return }
                do {
                    try await clock.sleep(for: .milliseconds(Int64((remaining * 1000).rounded(.up))))
                } catch {
                    return
                }
            }
        }
    }

    /// Publie le morceau en cours et rend le temps qu'il lui reste.
    private func publishCurrentTrack() -> TimeInterval {
        let (index, position) = current
        if index != trackIndex { trackIndex = index }
        return tracks[index].duration - position
    }
}
