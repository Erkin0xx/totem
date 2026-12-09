import Foundation

@MainActor
protocol WeatherService: TotemService {
    var snapshot: WeatherSnapshot? { get }
    var nowcast: RainNowcast? { get }
    var status: FetchStatus { get }
    /// Après un échec, heure à partir de laquelle un nouvel appel partira ; nil hors attente.
    var retryAt: Date? { get }

    func start() async
    func stop()
    /// Prévisions. Sans `force`, le cache encore frais est servi.
    func refresh(force: Bool) async
    /// Pluie dans l'heure (`minutely_15`).
    func refreshNowcast() async
}

extension WeatherService {
    var retryAt: Date? { nil }
    var today: DayForecast? { snapshot?.daily.first }
}
