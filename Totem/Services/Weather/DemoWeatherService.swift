import Foundation

/// Données de la référence web, complétées à 7 jours et avec une averse dans 20 minutes.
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

    func start() async {}
    func stop() {}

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
            return HourForecast(time: start, temperatureC: temperature,
                                precipitationProbability: index < 8 ? 10 : 40,
                                weatherCode: index < 8 ? 2 : 61)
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
        snapshot = WeatherSnapshot(current: current, hourly: hourly, daily: daily, fetchedAt: now)
        airQuality = AirQuality(europeanAqi: 32, pollens: [
            PollenLevel(kind: .grass, value: 4), PollenLevel(kind: .birch, value: 0), PollenLevel(kind: .alder, value: 12),
        ], fetchedAt: now)
        let quarterStart = time.calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let slots = (0..<8).map { index -> RainSlot in
            let start = quarterStart.addingTimeInterval(Double(index) * 900)
            let minutesAhead = start.timeIntervalSince(now) / 60
            return RainSlot(start: start, precipitationMm: (15...45).contains(minutesAhead) ? 0.6 : 0)
        }
        nowcast = RainNowcast(slots: slots, fetchedAt: now)
        status = .loaded
    }
}
