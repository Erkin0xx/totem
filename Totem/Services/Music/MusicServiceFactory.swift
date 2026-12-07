import Foundation

@MainActor
enum MusicServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any MusicService {
        DemoMusicService(clock: environment.clock)
    }
}
