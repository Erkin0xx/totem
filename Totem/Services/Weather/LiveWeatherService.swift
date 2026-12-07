import Foundation

/// Dernières données reçues, relues au démarrage pour afficher la météo hors ligne avec son heure.
struct WeatherCacheEntry: Codable, Sendable {
    var forecast: ForecastData?
    var airQuality: AirQuality?
    var nowcast: RainNowcast?
}

/// Open-Meteo, appelé directement, sans clé.
@MainActor
@Observable
final class LiveWeatherService: WeatherService {
    static let forecastTTL: TimeInterval = 15 * 60
    static let nowcastTTL: TimeInterval = 5 * 60
    static let failureBackoff: TimeInterval = 60
    static let tick: Duration = .seconds(60)
    static let cacheKey = "weather-cache"
    /// Au-delà, une qualité de l'air qui n'a pas pu être renouvelée n'est plus affichée.
    static let airQualityMaxAge: TimeInterval = 30 * 60

    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var snapshot: WeatherSnapshot?
    private(set) var airQuality: AirQuality?
    private(set) var nowcast: RainNowcast?
    private(set) var status = FetchStatus.idle
    private(set) var retryAt: Date?

    @ObservationIgnored private var forecast: ForecastData?
    @ObservationIgnored private var lastAirQuality: AirQuality?
    @ObservationIgnored private var forecastTask: Task<Void, Never>?
    @ObservationIgnored private var nowcastTask: Task<Void, Never>?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var scheduledRetry: Task<Void, Never>?
    @ObservationIgnored private var lastForecastFailure: Date?
    @ObservationIgnored private var lastNowcastFailure: Date?

    private let transport: any HTTPTransport
    private let clock: any AppClock
    private let time: TimeContext
    private let store: any LocalStore
    private let coordinates: @MainActor () -> Coordinates

    init(transport: any HTTPTransport, clock: any AppClock, time: TimeContext, store: any LocalStore,
         coordinates: @escaping @MainActor () -> Coordinates) {
        self.transport = transport
        self.clock = clock
        self.time = time
        self.store = store
        self.coordinates = coordinates
        loadCache()
    }

    func start() async {
        guard loop == nil else { return }
        let clock = self.clock
        // La référence forte ne vit que le temps des appels, pas de l'attente : un service libéré arrête sa boucle.
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    guard let self else { return }
                    await self.refresh(force: false)
                    await self.refreshNowcast()
                }
                do { try await clock.sleep(for: Self.tick) } catch { return }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        scheduledRetry?.cancel()
        scheduledRetry = nil
    }

    func refresh(force: Bool) async {
        if let forecastTask {
            await forecastTask.value
            return
        }
        let now = clock.now
        let coordinates = coordinates()
        if let forecast, forecast.coordinates != coordinates {
            forgetPlace()
        }
        republish(now: now)
        if !force, let forecast, forecast.coordinates == coordinates,
           now.timeIntervalSince(forecast.fetchedAt) < Self.forecastTTL {
            return
        }
        if let lastForecastFailure, now.timeIntervalSince(lastForecastFailure) < Self.failureBackoff {
            if force { scheduleRetry(at: lastForecastFailure.addingTimeInterval(Self.failureBackoff)) }
            return
        }
        let task = Task { await self.fetchForecast(coordinates: coordinates) }
        forecastTask = task
        await task.value
        forecastTask = nil
    }

    func refreshNowcast() async {
        if let forecastTask {
            await forecastTask.value
            return
        }
        if let nowcastTask {
            await nowcastTask.value
            return
        }
        let now = clock.now
        let coordinates = coordinates()
        guard forecast?.coordinates == coordinates else { return }
        if let nowcast, now.timeIntervalSince(nowcast.fetchedAt) < Self.nowcastTTL { return }
        for failure in [lastNowcastFailure, lastForecastFailure].compactMap({ $0 })
        where now.timeIntervalSince(failure) < Self.failureBackoff {
            return
        }
        let task = Task { await self.fetchNowcast(coordinates: coordinates) }
        nowcastTask = task
        await task.value
        nowcastTask = nil
    }

    // MARK: Appels

    private func fetchForecast(coordinates: Coordinates) async {
        let startedAt = clock.now
        if snapshot == nil { status = .loading }
        let transport = self.transport
        async let forecastResult = Self.download(OpenMeteo.forecastURL(coordinates), transport: transport)
        async let airResult = Self.download(OpenMeteo.airQualityURL(coordinates), transport: transport)
        let (forecastData, airData) = await (forecastResult, airResult)
        let now = clock.now

        switch airData.flatMap({ data in Result { try OpenMeteoParser.airQuality(data, fetchedAt: now) } }) {
        case .success(let value):
            lastAirQuality = value
        case .failure(let error):
            // La qualité de l'air seule en échec n'empêche pas de servir les prévisions.
            Log.weather.error("Qualité de l'air indisponible : \(error.localizedDescription, privacy: .public)")
        }

        let time = self.time
        switch forecastData.flatMap({ data in
            Result { try OpenMeteoParser.forecast(data, coordinates: coordinates, fetchedAt: now, time: time) }
        }) {
        case .success(let value):
            forecast = value
            nowcast = RainNowcast(slots: value.rain, fetchedAt: now)
            lastForecastFailure = nil
            lastNowcastFailure = nil
            retryAt = nil
            status = .loaded
            health = .ok
            let elapsed = now.timeIntervalSince(startedAt)
            Log.weather.info("Prévisions reçues en \(elapsed, format: .fixed(precision: 1)) s, \(value.hours.count) heures, \(value.days.count) jours")
        case .failure(let error):
            lastForecastFailure = now
            retryAt = now.addingTimeInterval(Self.failureBackoff)
            let message = error.localizedDescription
            Log.weather.error("Prévisions indisponibles : \(message, privacy: .public)")
            if let forecast, forecast.coordinates == coordinates {
                let since = FrenchFormat(time: time).clock(forecast.fetchedAt)
                status = .stale(message)
                health = .degraded("Hors ligne, données de \(since).")
            } else {
                status = .failed(message)
                health = .unavailable(message)
            }
        }
        republish(now: now)
        saveCache()
    }

    private func fetchNowcast(coordinates: Coordinates) async {
        let result = await Self.download(OpenMeteo.nowcastURL(coordinates), transport: transport)
        let now = clock.now
        switch result.flatMap({ data in Result { try OpenMeteoParser.rain(data) } }) {
        case .success(let slots):
            nowcast = RainNowcast(slots: slots, fetchedAt: now)
            lastNowcastFailure = nil
            saveCache()
        case .failure(let error):
            lastNowcastFailure = now
            Log.weather.error("Pluie dans l'heure indisponible : \(error.localizedDescription, privacy: .public)")
        }
    }

    /// « Réessayer » pendant l'attente après un échec : l'appel part dès la fin de l'attente au lieu d'être
    /// ignoré, ce qui rend vrai le « Nouvel essai dans N s » affiché.
    private func scheduleRetry(at date: Date) {
        guard scheduledRetry == nil else { return }
        let clock = self.clock
        scheduledRetry = Task { [weak self] in
            do { try await clock.sleep(until: date) } catch { return }
            guard let self else { return }
            self.scheduledRetry = nil
            guard self.lastForecastFailure != nil else { return }
            await self.refresh(force: true)
        }
    }

    nonisolated private static func download(_ url: URL, transport: any HTTPTransport) async -> Result<Data, any Error> {
        do {
            let (data, response) = try await transport.data(for: OpenMeteo.request(url))
            guard (200..<300).contains(response.statusCode) else {
                return .failure(HTTPError.status(response.statusCode, nil))
            }
            return .success(data)
        } catch {
            return .failure(error)
        }
    }

    // MARK: Publication et cache

    /// Nouveau lieu : rien de l'ancien ne doit s'afficher sous son nom, même si le premier appel échoue.
    private func forgetPlace() {
        Log.weather.info("Lieu changé, données de l'ancien lieu oubliées")
        forecast = nil
        lastAirQuality = nil
        nowcast = nil
        lastForecastFailure = nil
        lastNowcastFailure = nil
        retryAt = nil
        scheduledRetry?.cancel()
        scheduledRetry = nil
        status = .idle
        health = .loading
    }

    private func republish(now: Date) {
        snapshot = forecast.map { WeatherWindow.snapshot($0, now: now, time: time) }
        let air = lastAirQuality.flatMap { now.timeIntervalSince($0.fetchedAt) < Self.airQualityMaxAge ? $0 : nil }
        if air != airQuality { airQuality = air }
    }

    private func loadCache() {
        guard let entry = store.load(WeatherCacheEntry.self, key: Self.cacheKey) else { return }
        guard entry.forecast?.coordinates == coordinates() else { return }
        forecast = entry.forecast
        lastAirQuality = entry.airQuality
        nowcast = entry.nowcast
        republish(now: clock.now)
        health = .ok
        if let fetchedAt = entry.forecast?.fetchedAt {
            Log.weather.info("Météo en cache du \(self.time.iso8601(fetchedAt), privacy: .public)")
        }
    }

    private func saveCache() {
        do {
            try store.save(WeatherCacheEntry(forecast: forecast, airQuality: lastAirQuality, nowcast: nowcast), key: Self.cacheKey)
        } catch {
            Log.weather.error("Cache météo non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}
