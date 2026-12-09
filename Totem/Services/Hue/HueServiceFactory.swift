import Foundation

@MainActor
enum HueServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any HueService {
        switch mode {
        case .live: LiveHueService(environment: environment, settings: settings)
        case .demo: DemoHueService(settings: settings, household: environment.demoHousehold)
        }
    }
}
