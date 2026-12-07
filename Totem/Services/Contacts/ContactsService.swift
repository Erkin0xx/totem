import Foundation

@MainActor
protocol ContactsService: TotemService {
    /// Prochains anniversaires, du plus proche au plus lointain.
    var upcomingBirthdays: [Birthday] { get }

    func requestAccess() async
    func refresh() async
}

@MainActor
@Observable
final class DemoContactsService: ContactsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    private(set) var upcomingBirthdays: [Birthday] = []
    private let clock: any AppClock
    private let time: TimeContext

    init(clock: any AppClock, time: TimeContext) {
        self.clock = clock
        self.time = time
        build()
    }

    func requestAccess() async {}
    func refresh() async { build() }

    private func build() {
        let now = clock.now
        upcomingBirthdays = [
            Birthday(id: "demo-maman", name: "Maman", date: time.startOfDay(now, offsetDays: 1), age: 61),
            Birthday(id: "demo-thomas", name: "Thomas", date: time.startOfDay(now, offsetDays: 6), age: 34),
            Birthday(id: "demo-chloe", name: "Chloé", date: time.startOfDay(now, offsetDays: 19), age: nil),
        ]
    }
}

@MainActor
enum ContactsServiceFactory {
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any ContactsService {
        DemoContactsService(clock: environment.clock, time: environment.time)
    }
}
