import Foundation

@MainActor
protocol ContactsService: TotemService {
    /// Prochains anniversaires, du plus proche au plus lointain.
    var upcomingBirthdays: [Birthday] { get }
    /// Tous les anniversaires des `days` prochains jours, aujourd'hui compris, sans limite de nombre.
    func birthdays(withinDays days: Int) -> [Birthday]

    func requestAccess() async
    func refresh() async
}

/// Démo : un anniversaire aujourd'hui, un demain, un la semaine prochaine.
@MainActor
@Observable
final class DemoContactsService: ContactsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private let clock: any AppClock
    private let time: TimeContext
    private var contacts: [ContactBirthday] = []

    init(clock: any AppClock, time: TimeContext) {
        self.clock = clock
        self.time = time
        build()
    }

    var upcomingBirthdays: [Birthday] {
        BirthdayRules.upcoming(contacts, now: clock.now, time: time)
    }

    func birthdays(withinDays days: Int) -> [Birthday] {
        BirthdayRules.upcoming(contacts, now: clock.now, time: time, withinDays: days)
    }

    func requestAccess() async {}
    func refresh() async { build() }

    private func build() {
        let today = time.startOfDay(clock.now)
        func contact(_ id: String, _ name: String, inDays days: Int, age: Int?) -> ContactBirthday {
            let date = time.startOfDay(today, offsetDays: days)
            let parts = time.calendar.dateComponents([.year, .month, .day], from: date)
            return ContactBirthday(id: id, name: name, month: parts.month ?? 1, day: parts.day ?? 1,
                                   year: age.map { (parts.year ?? 2000) - $0 })
        }
        contacts = [
            contact("demo-chloe", "Chloé", inDays: 0, age: nil),
            contact("demo-maman", "Maman", inDays: 1, age: 61),
            contact("demo-thomas", "Thomas", inDays: 6, age: 34),
            contact("demo-julien", "Julien", inDays: 19, age: 40),
        ]
    }
}

@MainActor
enum ContactsServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any ContactsService {
        switch mode {
        case .demo: DemoContactsService(clock: environment.clock, time: environment.time)
        case .live: LiveContactsService(source: ContactsFrameworkSource(), clock: environment.clock, time: environment.time)
        }
    }
}
