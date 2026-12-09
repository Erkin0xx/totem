import Foundation

/// Pluie de la démo : par défaut une averse dans 15 à 30 minutes. Les deux autres cas servent aux captures de la
/// page Météo (`-TotemDemoRain later` ou `dry`, en Debug).
enum DemoRain: String, Sendable {
    /// Averse dans l'heure.
    case soon
    /// Rien dans l'heure, une heure pluvieuse probable dans l'après-midi ou la soirée.
    case later
    /// Rien dans les 24 heures.
    case dry
}

/// Données de la référence web, complétées à 10 jours et 24 heures, avec une averse dans 15 à 30 minutes.
@MainActor
@Observable
final class DemoWeatherService: WeatherService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var snapshot: WeatherSnapshot?
    private(set) var nowcast: RainNowcast?
    private(set) var status = FetchStatus.idle

    private let clock: any AppClock
    private let time: TimeContext
    private let rain: DemoRain

    init(clock: any AppClock, time: TimeContext, rain: DemoRain = .soon) {
        self.clock = clock
        self.time = time
        self.rain = rain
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
        let isDay = (8..<18).contains(hour)
        let current = CurrentWeather(temperatureC: 9, apparentC: 7, weatherCode: 2, isDay: isDay, windKmh: 12,
                                     humidity: 78, windDirection: 290, gustsKmh: 31,
                                     uvIndex: Self.uv(at: Double(hour)))
        let hourStart = time.calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let hourly = (0..<WeatherWindow.hourCount).map { index -> HourForecast in
            let start = hourStart.addingTimeInterval(Double(index) * 3600)
            let wallHour = Double(time.calendar.component(.hour, from: start))
            let temperature = 8 + jsRound(3 * sin((wallHour - 9) / 24 * 2 * .pi))
            let (probability, code) = sky(hourIndex: index)
            return HourForecast(time: start, temperatureC: temperature, precipitationProbability: probability,
                                weatherCode: code, isDay: (8..<18).contains(Int(wallHour)), clouds: Self.demoClouds,
                                uvIndex: Self.uv(at: wallHour))
        }
        let table: [(Double, Double, Int, Int?, Double)] = [
            (5, 11, 2, 10, 2), (6, 12, 61, 70, 1), (4, 10, 3, 30, 1), (2, 9, 0, 0, 2), (3, 10, 1, 5, 2),
            (4, 13, 80, 45, 1), (6, 14, 2, 15, 2), (5, 12, 3, 20, 1), (7, 15, 1, 0, 2), (6, 13, 61, 60, 1),
        ]
        let daily = table.enumerated().map { offset, row -> DayForecast in
            let day = time.startOfDay(now, offsetDays: offset)
            return DayForecast(date: day, minC: row.0, maxC: row.1, weatherCode: row.2,
                               precipitationProbabilityMax: row.3,
                               sunrise: time.date(on: day, at: WallClock(hour: 8, minute: 14)),
                               sunset: time.date(on: day, at: WallClock(hour: 17, minute: 21)),
                               uvIndexMax: row.4)
        }
        // Nébulosités sur deux jours : le ciel du soir se calcule aussi le matin, quand le coucher est loin.
        let cloudHours = (0..<48).map { index in
            HourForecast(time: time.startOfDay(now).addingTimeInterval(Double(index) * 3600), temperatureC: 8,
                         weatherCode: 2, clouds: Self.demoClouds)
        }
        snapshot = WeatherSnapshot(current: current, hourly: hourly, daily: daily, fetchedAt: now,
                                   sunsetSky: SunsetSkyRules.outlook(hours: cloudHours, days: daily, now: now, time: time))
        // Quarts d'heure calés sur :00, :15, :30 et :45 comme ceux d'Open-Meteo, du précédent au huitième suivant.
        // Le premier pluvieux est celui d'après le prochain : il commence dans 15 à 30 minutes.
        let quarter = (now.timeIntervalSince1970 / RainSlot.duration).rounded(.down) * RainSlot.duration
        let slots = (0..<9).map { index -> RainSlot in
            let start = Date(timeIntervalSince1970: quarter + Double(index - 1) * RainSlot.duration)
            let millimeters: Double = switch (rain, index) {
            case (.soon, 3): 0.4
            case (.soon, 4): 1.2
            case (.soon, 5): 0.6
            default: 0
            }
            return RainSlot(start: start, precipitationMm: millimeters)
        }
        nowcast = RainNowcast(slots: slots, fetchedAt: now)
        status = .loaded
    }

    /// Probabilité de pluie et ciel de l'heure `index` (0 : l'heure en cours).
    private func sky(hourIndex index: Int) -> (Int, Int) {
        switch rain {
        case .soon: index < 8 ? (10, 2) : (index < 14 ? (40, 61) : (20, 3))
        case .later: index == 5 || index == 6 ? (60, 61) : (10, 2)
        case .dry: (5, index < 10 ? 1 : 2)
        }
    }

    /// Indice UV d'un ciel de décembre : jusqu'à 2 vers 13 h, rien la nuit.
    private static func uv(at wallHour: Double) -> Double {
        guard (8..<18).contains(wallHour) else { return 0 }
        return max(0, jsRound(2.4 * sin((wallHour - 8) / 10 * .pi) * 10) / 10)
    }
}
