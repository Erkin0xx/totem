import Foundation
@testable import Totem

/// `HouseActions` qui note les appels et éteint vraiment le Hue de démo.
@MainActor
final class RecordingHouse: HouseActions {
    let hue: any HueService
    var calls: [String] = []

    init(hue: any HueService) {
        self.hue = hue
    }

    func allOff() async throws {
        calls.append("allOff")
        try await hue.allOff()
    }

    func activateScene(named name: String, room: String?) async throws { calls.append("scene \(name)") }
    func setRoom(named name: String, on: Bool?, brightness: Int?) async throws { calls.append("room \(name)") }
    func music(_ action: MusicAction) async { calls.append("music \(action.rawValue)") }
    func activateMode(_ mode: HouseMode) async throws { calls.append("mode \(mode.rawValue)") }
    func deactivateMode(_ mode: HouseMode) async throws {}
}

/// Agenda réglable : accès, statuts et événements fournis par le test.
@MainActor
@Observable
final class StubCalendarService: CalendarService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    var authorization = CalendarAuthorization.fullAccess
    var events: [CalendarEvent] = []
    var calendars: [CalendarInfo] = []
    var statuses: [DayStatus] = []

    func start() async {}
    func stop() {}
    func requestAccess() async {}
    func refresh() async {}
    func events(in interval: DateInterval) async -> [CalendarEvent] { events }

    func dayStatuses(in interval: DateInterval) async -> [DayStatus] {
        guard authorization == .fullAccess else { return [] }
        return statuses.filter { $0.interval.start < interval.end && $0.interval.end > interval.start }
    }

    func setStatus(_ kind: DayStatusKind, days: DateInterval) async throws {}
    func removeStatus(_ status: DayStatus) async throws {}
}

/// Météo réglable ; nil tant qu'aucun appel n'a réussi.
@MainActor
@Observable
final class StubWeatherService: WeatherService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    var snapshot: WeatherSnapshot?
    var airQuality: AirQuality?
    var nowcast: RainNowcast?
    var status = FetchStatus.idle

    func start() async {}
    func stop() {}
    func refresh(force: Bool) async {}
    func refreshNowcast() async {}
}

@MainActor
@Observable
final class StubMessagesService: MessagesService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    var visibleMessages: [Message] = []

    func start() async {}
    func stop() {}
    func refresh() async {}
}

@MainActor
final class TestAutomationHost: AutomationHost {
    let demoHue: DemoHueService
    let house: any HouseActions
    let recordingHouse: RecordingHouse
    let demoDevice: DemoDeviceService
    let stubWeather = StubWeatherService()
    let stubCalendar = StubCalendarService()
    let holidays: any HolidayService
    let demoPresence: DemoPresenceService
    let stubMessages = StubMessagesService()
    let demoNotifier = DemoNotifierService()
    let router: AppRouter
    let modes = ModeController()
    let settings: SettingsStore

    var hue: any HueService { demoHue }
    var device: any DeviceService { demoDevice }
    var weather: any WeatherService { stubWeather }
    var calendar: any CalendarService { stubCalendar }
    var presence: any PresenceService { demoPresence }
    var messages: any MessagesService { stubMessages }
    var notifier: any NotifierService { demoNotifier }

    init(clock: TestClock, time: TimeContext = .paris, settings: SettingsStore? = nil) {
        self.settings = settings ?? SettingsStore(store: InMemoryLocalStore())
        demoHue = DemoHueService(settings: self.settings)
        recordingHouse = RecordingHouse(hue: demoHue)
        house = recordingHouse
        demoDevice = DemoDeviceService(clock: clock)
        holidays = DemoHolidayService(time: time)
        demoPresence = DemoPresenceService(clock: clock)
        router = AppRouter(now: clock.now, clock: clock)
    }

    var sentTitles: [String] { demoNotifier.recentMessages.map(\.title) }
}

extension PresenceTransition {
    static func make(_ from: PresenceState, _ to: PresenceState, at date: Date) -> PresenceTransition {
        PresenceTransition(from: from, to: to,
                           event: PresenceEvent(id: UUID(), kind: to == .present ? .arrive : .leave, source: .wifi,
                                                createdAt: date))
    }
}

/// Fabrique un moteur sur un hôte de test, avec la chambre de démo pour la lumière du matin.
@MainActor
func makeEngine(at date: String, store: any LocalStore = InMemoryLocalStore(),
                configure: (inout AutomationSettings) -> Void = { _ in }) -> (AutomationEngine, TestAutomationHost, TestClock) {
    let clock = TestClock(iso(date))
    let host = TestAutomationHost(clock: clock)
    var settings = AutomationSettings()
    settings.morningRoomId = "demo-chambre"
    // Coupée par défaut depuis la décision 027 ; les tests de l'écran la supposent allumée.
    settings.screenBrightnessEnabled = true
    configure(&settings)
    host.settings.value.automations = settings
    let engine = AutomationEngine(host: host, clock: clock, time: .paris, store: store)
    return (engine, host, clock)
}

func status(_ kind: DayStatusKind, from first: String, through last: String) -> DayStatus {
    let time = TimeContext.paris
    let interval = DayStatusRules.days(from: iso(first), through: iso(last), time: time)
    return DayStatus(id: "\(kind.rawValue)-\(first)", kind: kind, interval: interval, isOwnedByTotem: true)
}

/// Mode sans effet, pour activer Bonne nuit ou Invité dans les tests.
@MainActor
final class InertModeHandler: HouseModeHandler {
    let mode: HouseMode

    init(_ mode: HouseMode) {
        self.mode = mode
    }

    func activate() async throws {}
    func deactivate() async throws {}
}
