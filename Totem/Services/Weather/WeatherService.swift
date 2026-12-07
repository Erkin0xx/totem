import Foundation

@MainActor
protocol WeatherService: TotemService {
    var snapshot: WeatherSnapshot? { get }
    var airQuality: AirQuality? { get }
    var nowcast: RainNowcast? { get }
    var status: FetchStatus { get }

    func start() async
    func stop()
    /// Prévisions et qualité de l'air. Sans `force`, le cache encore frais est servi.
    func refresh(force: Bool) async
    /// Pluie dans l'heure (`minutely_15`).
    func refreshNowcast() async
}

extension WeatherService {
    var today: DayForecast? { snapshot?.daily.first }
}
