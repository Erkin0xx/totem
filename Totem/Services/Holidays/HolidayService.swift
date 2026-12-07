import Foundation

@MainActor
protocol HolidayService: TotemService {
    func isHoliday(_ date: Date) async -> Bool
    func holidays(year: Int) async -> [Holiday]
}

/// Démo : dates fixes seulement. Le lot Météo et agenda ajoute l'API et le calcul de Pâques.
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
        let fixed: [(Int, Int, String)] = [
            (1, 1, "Jour de l'an"), (5, 1, "Fête du Travail"), (5, 8, "Victoire 1945"), (7, 14, "Fête nationale"),
            (8, 15, "Assomption"), (11, 1, "Toussaint"), (11, 11, "Armistice 1918"), (12, 25, "Noël"),
        ]
        return fixed.compactMap { month, day, name in
            time.calendar.date(from: DateComponents(year: year, month: month, day: day)).map { Holiday(date: $0, name: name) }
        }
    }
}

@MainActor
enum HolidayServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any HolidayService {
        DemoHolidayService(time: environment.time)
    }
}
