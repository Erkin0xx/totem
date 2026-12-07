import Foundation

@MainActor
enum MusicServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any MusicService {
        switch mode {
        case .live: LiveMusicService()
        case .demo: DemoMusicService(clock: environment.clock)
        }
    }
}
