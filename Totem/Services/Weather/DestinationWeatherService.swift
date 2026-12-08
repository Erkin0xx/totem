import Foundation

/// Prévisions du jour et du lendemain pour les destinations Waze et la ville saisie.
@MainActor
protocol DestinationWeatherService: TotemService {
    var forecasts: DestinationForecasts? { get }
    var status: FetchStatus { get }
    /// Fin de l'attente après un échec, annoncée par « Réessayer ».
    var retryAt: Date? { get }

    /// Un seul appel pour tous les lieux, selon `DestinationRefreshPolicy` : jamais page cachée.
    func refresh(places: [WeatherPlace], isVisible: Bool, force: Bool) async
    /// Recherche de ville par nom pour les Réglages.
    func search(_ name: String) async throws -> [WeatherPlace]
}

/// Open-Meteo, requête groupée, dernières prévisions gardées sur disque pour l'affichage hors ligne.
@MainActor
@Observable
final class LiveDestinationWeatherService: DestinationWeatherService {
    static let cacheKey = "destination-weather-cache"

    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var forecasts: DestinationForecasts?
    private(set) var status = FetchStatus.idle

    @ObservationIgnored private var lastFailure: Date?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var runningPlaces: [WeatherPlace]?

    private let transport: any HTTPTransport
    private let clock: any AppClock
    private let time: TimeContext
    private let store: any LocalStore

    var retryAt: Date? {
        lastFailure.map { $0.addingTimeInterval(DestinationRefreshPolicy.failureBackoff) }
    }

    init(transport: any HTTPTransport, clock: any AppClock, time: TimeContext, store: any LocalStore) {
        self.transport = transport
        self.clock = clock
        self.time = time
        self.store = store
        if let cached = store.load(DestinationForecasts.self, key: Self.cacheKey) {
            forecasts = cached
            health = .ok
        }
    }

    func refresh(places: [WeatherPlace], isVisible: Bool, force: Bool) async {
        // Un appel est en cours : pour les mêmes lieux, on s'y joint ; pour d'autres lieux (Réglages
        // changés pendant l'appel), on attend sa fin puis on refait un tour. La tâche se retire elle-même
        // de `running` avant que ceux qui l'attendent reprennent la main.
        while let running {
            let joined = runningPlaces == places
            await running.value
            if joined { return }
        }
        guard DestinationRefreshPolicy.shouldFetch(cached: forecasts, places: places, lastFailure: lastFailure,
                                                   now: clock.now, isVisible: isVisible, force: force) else { return }
        runningPlaces = places
        let task = Task {
            await self.fetch(places)
            self.running = nil
            self.runningPlaces = nil
        }
        running = task
        await task.value
    }

    func search(_ name: String) async throws -> [WeatherPlace] {
        guard let url = OpenMeteoGeocoding.searchURL(name) else { return [] }
        let (data, response) = try await transport.data(for: OpenMeteo.request(url))
        guard (200..<300).contains(response.statusCode) else { throw HTTPError.status(response.statusCode, nil) }
        return try OpenMeteoGeocoding.parse(data)
    }

    private func fetch(_ places: [WeatherPlace]) async {
        if forecasts?.key != places { status = .loading }
        do {
            let (data, response) = try await transport.data(for: OpenMeteo.request(OpenMeteoMulti.forecastURL(places)))
            guard (200..<300).contains(response.statusCode) else { throw HTTPError.status(response.statusCode, nil) }
            let value = DestinationForecasts(places: try OpenMeteoMulti.parse(data, places: places, time: time),
                                             fetchedAt: clock.now)
            forecasts = value
            lastFailure = nil
            status = .loaded
            health = .ok
            Log.weather.info("Météo de destination reçue pour \(places.count) lieux")
            do {
                try store.save(value, key: Self.cacheKey)
            } catch {
                Log.weather.error("Cache des destinations non enregistré : \(error.localizedDescription, privacy: .public)")
            }
        } catch {
            lastFailure = clock.now
            let message = error.localizedDescription
            Log.weather.error("Météo de destination indisponible : \(message, privacy: .public)")
            if forecasts != nil {
                status = .stale(message)
                health = .degraded("Destinations hors ligne.")
            } else {
                status = .failed(message)
                health = .unavailable(message)
            }
        }
    }
}

/// Démo : valeurs plausibles de décembre, stables pour un lieu donné.
@MainActor
@Observable
final class DemoDestinationWeatherService: DestinationWeatherService {
    /// Montrées en démo tant qu'aucune destination Waze n'est réglée, pour voir l'écran rempli.
    static let samplePlaces = [
        WeatherPlace(id: "demo-limoges", name: "Limoges", coordinates: Coordinates(latitude: 45.8336, longitude: 1.2611)),
        WeatherPlace(id: "demo-bordeaux", name: "Bordeaux", coordinates: Coordinates(latitude: 44.8378, longitude: -0.5792)),
        WeatherPlace(id: "demo-biarritz", name: "Biarritz", coordinates: Coordinates(latitude: 43.4806, longitude: -1.5568)),
    ]

    private static let table: [(min: Double, max: Double, code: Int, rain: Double, probability: Int, wind: Double, gusts: Double)] = [
        (2, 8, 3, 0, 10, 14, 28),
        (4, 11, 61, 3.4, 70, 22, 41),
        (7, 14, 80, 6.8, 85, 38, 64),
        (-1, 6, 0, 0, 0, 9, 18),
        (3, 9, 51, 0.6, 40, 17, 30),
        (5, 12, 2, 0, 15, 12, 25),
    ]

    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let retryAt: Date? = nil
    private(set) var forecasts: DestinationForecasts?
    private(set) var status = FetchStatus.idle

    private let clock: any AppClock
    private let time: TimeContext

    init(clock: any AppClock, time: TimeContext) {
        self.clock = clock
        self.time = time
    }

    func refresh(places: [WeatherPlace], isVisible: Bool, force: Bool) async {
        guard DestinationRefreshPolicy.shouldFetch(cached: forecasts, places: places, lastFailure: nil, now: clock.now,
                                                   isVisible: isVisible, force: force) else { return }
        let now = clock.now
        let forecasts = places.enumerated().map { index, place in
            PlaceForecast(place: place, days: (0..<OpenMeteoMulti.forecastDays).map { offset in
                let row = Self.table[(index * 2 + offset) % Self.table.count]
                return PlaceDayForecast(date: time.startOfDay(now, offsetDays: offset), minC: row.min, maxC: row.max,
                                        weatherCode: row.code, precipitationMm: row.rain,
                                        precipitationProbability: row.probability, windMaxKmh: row.wind,
                                        gustsMaxKmh: row.gusts)
            })
        }
        self.forecasts = DestinationForecasts(places: forecasts, fetchedAt: now)
        status = .loaded
    }

    func search(_ name: String) async throws -> [WeatherPlace] {
        guard name.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        return [
            WeatherPlace(id: DestinationPlaces.extraPlaceId, name: "Biarritz", coordinates: Coordinates(latitude: 43.4806, longitude: -1.5568),
                         detail: "Nouvelle-Aquitaine, France"),
            WeatherPlace(id: DestinationPlaces.extraPlaceId, name: "Carcassonne", coordinates: Coordinates(latitude: 43.2130, longitude: 2.3491),
                         detail: "Occitanie, France"),
        ]
    }
}

/// Radar et destinations de la page Météo, qui suivent le mode du domaine Météo.
@MainActor
struct WeatherExtras {
    var radar: any RadarService
    var destinations: any DestinationWeatherService
}

@MainActor
enum WeatherExtrasFactory {
    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> WeatherExtras {
        switch mode {
        case .demo:
            WeatherExtras(radar: DemoRadarService(clock: environment.clock, home: settings.value.weather.coordinates),
                          destinations: DemoDestinationWeatherService(clock: environment.clock, time: environment.time))
        case .live:
            WeatherExtras(radar: LiveRadarService(transport: environment.http, clock: environment.clock),
                          destinations: LiveDestinationWeatherService(transport: environment.http, clock: environment.clock,
                                                                      time: environment.time, store: environment.store))
        }
    }
}
