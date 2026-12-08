import Foundation

/// Données de la référence web, complétées à 7 jours et avec une averse dans 15 à 30 minutes.
@MainActor
@Observable
final class DemoWeatherService: WeatherService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var snapshot: WeatherSnapshot?
    private(set) var airQuality: AirQuality?
    private(set) var nowcast: RainNowcast?
    private(set) var status = FetchStatus.idle

    private let clock: any AppClock
    private let time: TimeContext

    init(clock: any AppClock, time: TimeContext) {
        self.clock = clock
        self.time = time
        build()
    }

    @ObservationIgnored private var loop: Task<Void, Never>?

    /// Quelques nuages hauts au-dessus d'un horizon dégagé : un coucher flamboyant à montrer en démo.
    static let demoClouds = CloudLayers(low: 8, mid: 20, high: 45, visibilityMeters: 30_000)

    /// Recalcule chaque minute pour que la démo reste cohérente avec l'heure (pluie toujours dans le quart d'heure
    /// d'après le suivant).
    func start() async {
        guard loop == nil else { return }
        let clock = self.clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do { try await clock.sleep(for: .seconds(60)) } catch { return }
                guard let self else { return }
                self.build()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func refresh(force: Bool) async { build() }
    func refreshNowcast() async { build() }

    private func build() {
        let now = clock.now
        let hour = time.calendar.component(.hour, from: now)
        let current = CurrentWeather(temperatureC: 9, apparentC: 7, weatherCode: 2,
                                     isDay: (8..<18).contains(hour), windKmh: 12, humidity: 78)
        let hourStart = time.calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let hourly = (0..<12).map { index -> HourForecast in
            let start = hourStart.addingTimeInterval(Double(index) * 3600)
            let wallHour = Double(time.calendar.component(.hour, from: start))
            let temperature = 8 + jsRound(3 * sin((wallHour - 9) / 24 * 2 * .pi))
            let isDay = (8..<18).contains(Int(wallHour))
            return HourForecast(time: start, temperatureC: temperature,
                                precipitationProbability: index < 8 ? 10 : 40,
                                weatherCode: index < 8 ? 2 : 61, isDay: isDay, clouds: Self.demoClouds)
        }
        let table: [(Double, Double, Int, Int?)] = [
            (5, 11, 2, 10), (6, 12, 61, 70), (4, 10, 3, 30), (2, 9, 0, 0), (3, 10, 1, 5), (4, 13, 80, 45), (6, 14, 2, 15),
        ]
        let daily = table.enumerated().map { offset, row -> DayForecast in
            let day = time.startOfDay(now, offsetDays: offset)
            return DayForecast(date: day, minC: row.0, maxC: row.1, weatherCode: row.2,
                               precipitationProbabilityMax: row.3,
                               sunrise: time.date(on: day, at: WallClock(hour: 8, minute: 14)),
                               sunset: time.date(on: day, at: WallClock(hour: 17, minute: 21)))
        }
        // Nébulosités sur deux jours : le ciel du soir se calcule aussi le matin, quand le coucher est loin.
        let cloudHours = (0..<48).map { index in
            HourForecast(time: time.startOfDay(now).addingTimeInterval(Double(index) * 3600), temperatureC: 8,
                         weatherCode: 2, clouds: Self.demoClouds)
        }
        snapshot = WeatherSnapshot(current: current, hourly: hourly, daily: daily, fetchedAt: now,
                                   sunsetSky: SunsetSkyRules.outlook(hours: cloudHours, days: daily, now: now, time: time))
        airQuality = AirQuality(europeanAqi: 32, pollens: [
            PollenLevel(kind: .alder, value: 22), PollenLevel(kind: .grass, value: 3), PollenLevel(kind: .birch, value: 0),
            PollenLevel(kind: .olive, value: 0), PollenLevel(kind: .mugwort, value: 0), PollenLevel(kind: .ragweed, value: 0),
        ], fetchedAt: now)
        // Quarts d'heure calés sur :00, :15, :30 et :45 comme ceux d'Open-Meteo, du précédent au huitième suivant.
        // Le premier pluvieux est celui d'après le prochain : il commence dans 15 à 30 minutes.
        let quarter = (now.timeIntervalSince1970 / RainSlot.duration).rounded(.down) * RainSlot.duration
        let slots = (0..<9).map { index -> RainSlot in
            let start = Date(timeIntervalSince1970: quarter + Double(index - 1) * RainSlot.duration)
            let millimeters: Double = switch index {
            case 3: 0.4
            case 4: 1.2
            case 5: 0.6
            default: 0
            }
            return RainSlot(start: start, precipitationMm: millimeters)
        }
        nowcast = RainNowcast(slots: slots, fetchedAt: now)
        status = .loaded
    }
}
