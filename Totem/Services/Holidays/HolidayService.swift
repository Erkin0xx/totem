import Foundation

@MainActor
protocol HolidayService: TotemService {
    func isHoliday(_ date: Date) async -> Bool
    func holidays(year: Int) async -> [Holiday]
}

/// Démo : le calcul local complet (dates fixes et fêtes mobiles), sans réseau.
@MainActor
@Observable
final class DemoHolidayService: HolidayService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private let time: TimeContext

    init(time: TimeContext) {
        self.time = time
    }

    func isHoliday(_ date: Date) async -> Bool {
        let year = time.calendar.component(.year, from: date)
        let day = time.startOfDay(date)
        return await holidays(year: year).contains { $0.date == day }
    }

    func holidays(year: Int) async -> [Holiday] {
        HolidayRules.computed(year: year, time: time)
    }
}

@MainActor
enum HolidayServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any HolidayService {
        switch mode {
        case .demo:
            DemoHolidayService(time: environment.time)
        case .live:
            LiveHolidayService(transport: environment.http, clock: environment.clock, time: environment.time,
                               store: environment.store)
        }
    }
}
