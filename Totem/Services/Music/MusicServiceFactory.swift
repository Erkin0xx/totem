import Foundation

@MainActor
enum MusicServiceFactory {
    static let isLiveAvailable = true

    /// `-TotemMusicIdle YES` en Debug : la démo commence sans rien dans la file, pour la capture de l'accueil au repos.
    private static var startsIdle: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "TotemMusicIdle")
        #else
        false
        #endif
    }

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any MusicService {
        switch mode {
        case .live: LiveMusicService()
        case .demo: DemoMusicService(clock: environment.clock, startsIdle: startsIdle)
        }
    }
}
