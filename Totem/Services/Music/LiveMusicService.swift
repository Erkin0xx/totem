import AVFoundation
import MediaPlayer
import UIKit

/// Pilote l'app Musique par `MPMusicPlayerController.systemMusicPlayer`. MediaPlayer est lié au fil
/// principal : tout reste sur le main actor.
@MainActor
@Observable
final class LiveMusicService: MusicService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var authorization: MusicAuthorization
    private(set) var isPlaying = false
    private(set) var playlists: [Playlist] = []
    private(set) var volume: Double

    /// Morceau en cours sans la position, lue à la demande (elle avance sans notification).
    private var current: NowPlaying?

    /// Le simulateur n'a pas de volume système : volume simulé.
    #if targetEnvironment(simulator)
    private static let canDriveSystemVolume = false
    #else
    private static let canDriveSystemVolume = true
    #endif

    var drivesSystemVolume: Bool { Self.canDriveSystemVolume }

    @ObservationIgnored private let player = MPMusicPlayerController.systemMusicPlayer
    /// Observateurs permanents, annulés par `stop()`.
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var stateCheckTask: Task<Void, Never>?
    @ObservationIgnored private var setupTask: Task<Void, Never>?
    @ObservationIgnored private var volumeObservation: NSKeyValueObservation?
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private var currentItemId: MPMediaEntityPersistentID?
    @ObservationIgnored private var playlistArtworkCache: [Playlist.ID: UIImage] = [:]

    private static let artworkSide: CGFloat = 600

    init() {
        authorization = Self.map(MPMediaLibrary.authorizationStatus())
        volume = Self.canDriveSystemVolume ? Double(AVAudioSession.sharedInstance().outputVolume) : 0.42
    }

    var nowPlaying: NowPlaying? {
        guard var item = current else { return nil }
        let time = player.currentPlaybackTime
        item.position = time.isFinite ? max(0, time) : nil
        return item
    }

    // MARK: Cycle de vie

    func start() async {
        updateHealth()
        observeVolume()
        // Les notifications manquées en arrière-plan ne sont pas rejouées, et iOS peut avoir désactivé la session audio.
        observe(UIApplication.willEnterForegroundNotification) { $0.willEnterForeground() }
        switch authorization {
        case .authorized:
            beginObserving()
        case .notDetermined:
            // La demande ouvre une alerte système : on ne la fait pas attendre au démarrage.
            setupTask = Task { [weak self] in await self?.requestAuthorization() }
        case .denied, .restricted:
            Log.music.notice("Accès à Musique refusé")
        }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        [artworkTask, stateCheckTask, setupTask].forEach { $0?.cancel() }
        volumeObservation?.invalidate()
        volumeObservation = nil
        if isObserving {
            player.endGeneratingPlaybackNotifications()
            MPMediaLibrary.default().endGeneratingLibraryChangeNotifications()
            isObserving = false
        }
    }

    func requestAuthorization() async {
        let status = await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0) }
        }
        authorization = Self.map(status)
        Log.music.info("Autorisation Musique : \(String(describing: self.authorization), privacy: .public)")
        updateHealth()
        if authorization == .authorized { beginObserving() }
    }

    // MARK: Lecture

    func play() async {
        player.play()
        isPlaying = true
        confirmPlaybackState()
    }

    func pause() async {
        player.pause()
        isPlaying = false
    }

    func next() async {
        player.skipToNextItem()
        refreshNowPlaying()
    }

    func previous() async {
        player.skipToPreviousItem()
        refreshNowPlaying()
    }

    func playPlaylist(_ id: Playlist.ID) async throws {
        guard authorization == .authorized else { throw MusicError.notAuthorized }
        guard let playlist = Self.mediaPlaylist(id) else { throw MusicError.playlistNotFound }
        player.setQueue(with: playlist)
        do {
            try await player.prepareToPlay()
        } catch {
            Log.music.error("Playlist non préparée : \(error.localizedDescription, privacy: .public)")
        }
        player.play()
        isPlaying = true
        confirmPlaybackState()
        refreshNowPlaying()
        Log.music.info("Playlist lancée : \(playlist.name ?? id, privacy: .public)")
    }

    func playlistArtwork(_ id: Playlist.ID, side: CGFloat) async -> UIImage? {
        if let cached = playlistArtworkCache[id] { return cached }
        guard authorization == .authorized,
              let artwork = Self.mediaPlaylist(id)?.representativeItem?.artwork,
              let image = await Self.thumbnail(artwork, side: side) else { return nil }
        playlistArtworkCache[id] = image
        return image
    }

    // MARK: Volume

    func setVolume(_ value: Double) {
        let target = VolumeRules.clamped(value)
        let previous = volume
        volume = target
        guard drivesSystemVolume else { return }
        if !SystemVolumeBridge.shared.setVolume(Float(target)) {
            volume = previous
        }
    }

    private func observeVolume() {
        guard drivesSystemVolume, volumeObservation == nil else { return }
        activateSession()
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in self?.volume = Double(value) }
        }
    }

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // `outputVolume` n'est observable que session active. La catégorie par défaut (soloAmbient)
            // couperait l'app Musique à l'activation : on passe en ambient, qui se mélange aux autres.
            if session.category == .soloAmbient {
                try session.setCategory(.ambient)
            }
            try session.setActive(true)
        } catch {
            Log.music.error("Session audio non activée : \(error.localizedDescription, privacy: .public)")
        }
        volume = Double(session.outputVolume)
    }

    private func willEnterForeground() {
        if drivesSystemVolume { activateSession() }
        guard isObserving else { return }
        refreshNowPlaying()
        refreshPlaybackState()
    }

    // MARK: Suivi du lecteur

    private func beginObserving() {
        guard !isObserving else { return }
        isObserving = true
        player.beginGeneratingPlaybackNotifications()
        MPMediaLibrary.default().beginGeneratingLibraryChangeNotifications()
        refreshNowPlaying()
        refreshPlaybackState()

        observe(.MPMusicPlayerControllerNowPlayingItemDidChange) { $0.refreshNowPlaying() }
        observe(.MPMusicPlayerControllerPlaybackStateDidChange) { $0.refreshPlaybackState() }
        observe(.MPMediaLibraryDidChange) { $0.loadPlaylists() }

        setupTask = Task { [weak self] in
            await Task.yield()
            self?.loadPlaylists()
        }
    }

    /// Sans filtre d'objet : `notifications(named:object:)` exige un objet `Sendable`, ce que le lecteur n'est pas.
    /// Totem n'a qu'un lecteur, le lecteur système.
    private func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (LiveMusicService) -> Void) {
        let notifications = NotificationCenter.default.notifications(named: name).map { _ in () }
        tasks.append(Task { [weak self] in
            for await _ in notifications {
                guard let self else { return }
                handler(self)
            }
        })
    }

    private func refreshPlaybackState() {
        isPlaying = player.playbackState == .playing
    }

    /// `play()` sans file d'attente ne joue rien et ne notifie pas toujours : on relit l'état peu après.
    private func confirmPlaybackState() {
        stateCheckTask?.cancel()
        stateCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.refreshPlaybackState()
        }
    }

    private func refreshNowPlaying() {
        guard let item = player.nowPlayingItem else {
            current = nil
            currentItemId = nil
            return
        }
        let duration = item.playbackDuration
        let isSameItem = currentItemId == item.persistentID
        current = NowPlaying(
            title: item.title?.nonEmptyTrimmed ?? "Titre inconnu",
            artist: item.artist?.nonEmptyTrimmed,
            album: item.albumTitle?.nonEmptyTrimmed,
            artwork: isSameItem ? current?.artwork : nil,
            duration: duration > 0 ? duration : nil,
            position: nil
        )
        guard !isSameItem else { return }
        currentItemId = item.persistentID
        artworkTask?.cancel()
        guard let artwork = item.artwork else { return }
        let itemId = item.persistentID
        artworkTask = Task { [weak self] in
            let image = await Self.thumbnail(artwork, side: Self.artworkSide)
            guard !Task.isCancelled, let self, self.currentItemId == itemId else { return }
            self.current?.artwork = image
        }
    }

    private func loadPlaylists() {
        guard authorization == .authorized else { return }
        let collections = MPMediaQuery.playlists().collections ?? []
        playlists = collections.compactMap { collection in
            guard let playlist = collection as? MPMediaPlaylist else { return nil }
            return Playlist(id: String(playlist.persistentID),
                            name: playlist.name?.nonEmptyTrimmed ?? "Sans titre",
                            itemCount: playlist.count)
        }
        playlistArtworkCache.removeAll()
        Log.music.info("Playlists chargées : \(self.playlists.count, privacy: .public)")
    }

    private func updateHealth() {
        health = switch authorization {
        case .authorized: .ok
        case .notDetermined: .notConfigured("Autoriser Totem à accéder à Musique.")
        case .denied, .restricted: .unavailable(MusicError.notAuthorized.errorDescription ?? "")
        }
    }

    // MARK: Outils

    private static func mediaPlaylist(_ id: Playlist.ID) -> MPMediaPlaylist? {
        guard let persistentId = UInt64(id) else { return nil }
        let query = MPMediaQuery.playlists()
        query.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: persistentId),
                                                          forProperty: MPMediaPlaylistPropertyPersistentID))
        return query.collections?.first as? MPMediaPlaylist
    }

    /// Pochette réduite : `image(at:)` rend souvent bien plus grand que demandé, coûteux sur l'A10.
    private static func thumbnail(_ artwork: MPMediaItemArtwork, side: CGFloat) async -> UIImage? {
        guard let image = artwork.image(at: CGSize(width: side, height: side)) else { return nil }
        let scale = min(1, side / max(image.size.width, image.size.height))
        guard scale < 1 else { return image }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return await image.byPreparingThumbnail(ofSize: size) ?? image
    }

    private static func map(_ status: MPMediaLibraryAuthorizationStatus) -> MusicAuthorization {
        switch status {
        case .authorized: .authorized
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }
}
