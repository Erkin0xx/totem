import Foundation

@MainActor
enum WeatherServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any WeatherService {
        DemoWeatherService(clock: environment.clock, time: environment.time)
    }
}
