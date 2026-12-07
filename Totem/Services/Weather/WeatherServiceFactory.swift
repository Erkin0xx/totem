import Foundation

@MainActor
enum WeatherServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any WeatherService {
        switch mode {
        case .demo:
            DemoWeatherService(clock: environment.clock, time: environment.time)
        case .live:
            LiveWeatherService(transport: environment.http, clock: environment.clock, time: environment.time,
                               store: environment.store, coordinates: { settings.value.weather.coordinates })
        }
    }
}
