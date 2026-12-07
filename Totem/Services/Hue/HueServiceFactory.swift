import Foundation

@MainActor
enum HueServiceFactory {
    /// Faux tant que le lot Hue n'a pas livré l'implémentation réelle.
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any HueService {
        DemoHueService()
    }
}
