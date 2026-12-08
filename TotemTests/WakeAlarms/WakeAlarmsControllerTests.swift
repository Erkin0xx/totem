import Foundation
import Testing
@testable import Totem

@MainActor
struct WakeAlarmsControllerTests {
    let paris = TimeContext.paris
    let wednesday = iso("2026-12-09T00:00:00+01:00")
    let settings = WakeAlarmSettings(
        alarms: [WallClock(hour: 7, minute: 15), WallClock(hour: 7, minute: 30)],
        usual: [.wednesday: WallClock(hour: 7, minute: 30)]
    )

    final class Box {
        var status: DayStatusKind?
    }

    func make(at now: String = "2026-12-08T21:00:00+01:00", box: Box = Box())
        -> (WakeAlarmsController, DemoWakeAlarmsService, DemoNotifierService) {
        let service = DemoWakeAlarmsService(time: paris)
        let notifier = DemoNotifierService()
        let settings = settings
        let controller = WakeAlarmsController(
            clock: TestClock(iso(now)), time: paris,
            service: { service }, settings: { settings },
            facts: { day in WakeDayFacts(day: day, status: box.status) },
            notifier: { notifier }
        )
        return (controller, service, notifier)
    }

    @Test func loadProposesTheDefaultForTomorrow() async {
        let (controller, _, _) = make()
        let snapshot = await controller.load()
        #expect(snapshot.choice.day == wednesday)
        #expect(snapshot.choice.isDefault)
        #expect(snapshot.choice.enabled == [WallClock(hour: 7, minute: 30)])
        #expect(snapshot.stored == nil)
    }

    @Test func savingANewChoiceNotifiesTheIPhone() async throws {
        let (controller, service, notifier) = make()
        let snapshot = await controller.load()
        let text = try await controller.save([WallClock(hour: 7, minute: 15)], snapshot: snapshot)
        let stored = try await service.choice(for: wednesday)
        #expect(stored?.enabled == [WallClock(hour: 7, minute: 15)])
        #expect(stored?.isDefault == false)
        #expect(notifier.recentMessages.first?.tag == WakeAlarmRules.pushTag)
        #expect(text.hasPrefix("Démo"))
    }

    @Test func savingTheSameChoiceAgainSendsNothing() async throws {
        let (controller, _, notifier) = make()
        _ = try await controller.save([WallClock(hour: 7, minute: 15)], snapshot: await controller.load())
        let again = try await controller.save([WallClock(hour: 7, minute: 15)], snapshot: await controller.load())
        #expect(notifier.recentMessages.count == 1)
        #expect(again == "Enregistré. Rien ne change pour l'iPhone.")
    }

    @Test func confirmingTheWrittenDefaultSendsNothing() async throws {
        let (controller, _, notifier) = make()
        await controller.ensureDefault()
        _ = try await controller.save([WallClock(hour: 7, minute: 30)], snapshot: await controller.load())
        #expect(notifier.recentMessages.isEmpty)
    }

    @Test func backgroundWritesTheDefaultAndFollowsTheCalendar() async throws {
        let box = Box()
        let (controller, service, notifier) = make(box: box)
        await controller.ensureDefault()
        #expect(try await service.choice(for: wednesday)?.enabled == [WallClock(hour: 7, minute: 30)])
        box.status = .rtt
        await controller.ensureDefault()
        let updated = try await service.choice(for: wednesday)
        #expect(updated?.enabled.isEmpty == true)
        #expect(updated?.reason == "RTT")
        #expect(updated?.isDefault == true)
        #expect(notifier.recentMessages.isEmpty)
    }

    @Test func backgroundNeverOverwritesErkisChoice() async throws {
        let box = Box()
        let (controller, service, _) = make(box: box)
        _ = try await controller.save([WallClock(hour: 7, minute: 15)], snapshot: await controller.load())
        box.status = .cp
        await controller.ensureDefault()
        let stored = try await service.choice(for: wednesday)
        #expect(stored?.enabled == [WallClock(hour: 7, minute: 15)])
        #expect(stored?.isDefault == false)
        // L'écran garde le choix d'Erki mais affiche la raison du jour.
        let snapshot = await controller.load()
        #expect(snapshot.choice.enabled == [WallClock(hour: 7, minute: 15)])
        #expect(snapshot.defaultChoice.reason == "CP")
    }

    @Test func afterMidnightTheChoiceStillTargetsTheComingMorning() async {
        let (controller, _, _) = make(at: "2026-12-09T00:45:00+01:00")
        #expect(controller.targetDay() == wednesday)
        let (later, _, _) = make(at: "2026-12-09T04:10:00+01:00")
        #expect(later.targetDay() == iso("2026-12-10T00:00:00+01:00"))
    }

    @Test func savingTheDefaultSelectionKeepsFollowingTheCalendar() async throws {
        let box = Box()
        let (controller, service, _) = make(box: box)
        _ = try await controller.save([WallClock(hour: 7, minute: 15)], snapshot: await controller.load())
        _ = try await controller.save([WallClock(hour: 7, minute: 30)], snapshot: await controller.load())
        #expect(try await service.choice(for: wednesday)?.isDefault == true)
        box.status = .rtt
        await controller.ensureDefault()
        #expect(try await service.choice(for: wednesday)?.enabled.isEmpty == true)
    }

    @Test func aDefaultReadBeforeErkisChoiceNeverOverwritesIt() async throws {
        let service = GatedWakeAlarmsService(time: paris)
        let settings = settings
        let controller = WakeAlarmsController(
            clock: TestClock(iso("2026-12-08T21:00:00+01:00")), time: paris,
            service: { service }, settings: { settings },
            facts: { day in WakeDayFacts(day: day) }, notifier: { DemoNotifierService() }
        )
        service.holdsReads = true
        let background = Task { await controller.ensureDefault() }
        while service.gate == nil { await Task.yield() }
        service.holdsReads = false
        _ = try await controller.save([WallClock(hour: 7, minute: 15)], snapshot: await controller.load())
        service.gate?.resume()
        await background.value
        let stored = try await service.choice(for: wednesday)
        #expect(stored?.isDefault == false)
        #expect(stored?.enabled == [WallClock(hour: 7, minute: 15)])
    }

    @Test func anotherServiceStartsWithAnEmptyCache() async throws {
        final class Holder {
            var service: DemoWakeAlarmsService
            init(_ service: DemoWakeAlarmsService) { self.service = service }
        }
        let first = DemoWakeAlarmsService(time: paris)
        let holder = Holder(first)
        let settings = settings
        let controller = WakeAlarmsController(
            clock: TestClock(iso("2026-12-08T21:00:00+01:00")), time: paris,
            service: { holder.service }, settings: { settings },
            facts: { day in WakeDayFacts(day: day) }, notifier: { DemoNotifierService() }
        )
        await controller.ensureDefault()
        #expect(try await first.choice(for: wednesday) != nil)
        let second = DemoWakeAlarmsService(time: paris)
        holder.service = second
        await controller.ensureDefault()
        #expect(try await second.choice(for: wednesday)?.enabled == [WallClock(hour: 7, minute: 30)])
    }

    @Test func changingTheSettingsWritesTheDefaultAtOnce() async throws {
        let store = SettingsStore(store: InMemoryLocalStore())
        let service = DemoWakeAlarmsService(time: paris)
        let controller = WakeAlarmsController(
            clock: TestClock(iso("2026-12-08T21:00:00+01:00")), time: paris,
            service: { service }, settings: { store.value.wakeAlarms },
            facts: { day in WakeDayFacts(day: day) }, notifier: { DemoNotifierService() }
        )
        controller.start()
        defer { controller.stop() }
        for _ in 0..<50 { await Task.yield() }
        #expect(try await service.choice(for: wednesday) == nil)
        store.value.wakeAlarms = settings
        var stored: WakeAlarmChoice?
        for _ in 0..<500 where stored == nil {
            await Task.yield()
            stored = try await service.choice(for: wednesday)
        }
        #expect(stored?.enabled == [WallClock(hour: 7, minute: 30)])
    }

    @Test func screenCannotOpenOverGuestMode() {
        let router = AppRouter()
        #expect(router.present(.guest))
        #expect(!router.present(.wakeAlarms))
        #expect(router.screen == .guest)
    }

    @Test func wakeAlarmsScreenReturnsHomeAfterInactivity() {
        #expect(!HomeReturnRules.isExempt(HomeReturnState(screen: .wakeAlarms)))
    }
}

/// Service dont la lecture peut rester suspendue : elle rend ce qu'elle a lu avant l'attente, comme une
/// réponse réseau partie avant qu'Erki n'enregistre.
@MainActor
final class GatedWakeAlarmsService: WakeAlarmsService {
    let mode = ServiceMode.live
    let health = ServiceHealth.ok
    let canWrite = true
    var holdsReads = false
    var gate: CheckedContinuation<Void, Never>?
    private var choices: [Date: WakeAlarmChoice] = [:]
    private let time: TimeContext

    init(time: TimeContext) {
        self.time = time
    }

    func choice(for day: Date) async throws -> WakeAlarmChoice? {
        let read = choices[time.startOfDay(day)]
        if holdsReads { await withCheckedContinuation { gate = $0 } }
        return read
    }

    func save(_ choice: WakeAlarmChoice) async throws {
        choices[time.startOfDay(choice.day)] = choice
    }

    func clear(_ day: Date) async throws {
        choices.removeValue(forKey: time.startOfDay(day))
    }
}
