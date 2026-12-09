import Foundation

@MainActor
enum WeatherServiceFactory {
    static let isLiveAvailable = true

    /// `-TotemDemoRain later` ou `dry` en Debug : la démo sans averse dans l'heure, pour les captures de la page.
    private static var demoRain: DemoRain {
        #if DEBUG
        UserDefaults.standard.string(forKey: "TotemDemoRain").flatMap(DemoRain.init(rawValue:)) ?? .soon
        #else
        .soon
        #endif
    }

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any WeatherService {
        switch mode {
        case .demo:
            DemoWeatherService(clock: environment.clock, time: environment.time, rain: demoRain)
        case .live:
            LiveWeatherService(transport: environment.http, clock: environment.clock, time: environment.time,
                               store: environment.store, coordinates: { settings.value.weather.coordinates })
        }
    }
}
