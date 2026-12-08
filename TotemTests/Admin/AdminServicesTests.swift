import Foundation
import Testing
@testable import Totem

@MainActor
struct AdminControllerTests {
    private let time = TimeContext.paris

    private func storeWith(_ data: AdminData) throws -> InMemoryLocalStore {
        let store = InMemoryLocalStore()
        try store.save(data, key: AdminController.dataKey)
        return store
    }

    private func controller(store: any LocalStore, clock: TestClock, notifier: DemoNotifierService,
                            quiet: Bool = false) -> AdminController {
        AdminController(store: store, clock: clock, time: time, seedsDemo: false, notifier: { notifier }, isQuiet: { quiet })
    }

    @Test func reminderIsSentOnceEvenAfterARestart() async throws {
        let ct = AdminDeadline(title: "Contrôle technique", date: AdminTestData.day("2027-01-08"), reminderDaysBefore: 30)
        let store = try storeWith(AdminData(deadlines: [ct]))
        let clock = TestClock(iso("2026-12-09T09:15:00+01:00"))
        let notifier = DemoNotifierService()
        let first = controller(store: store, clock: clock, notifier: notifier)
        await first.checkReminders()
        await first.checkReminders()
        #expect(notifier.recentMessages.map(\.title) == ["Échéance : Contrôle technique"])

        let restarted = controller(store: store, clock: clock, notifier: notifier)
        clock.advance(by: 3600)
        await restarted.checkReminders()
        #expect(notifier.recentMessages.count == 1)

        clock.set(iso("2027-01-07T10:00:00+01:00"))
        await restarted.checkReminders()
        await restarted.checkReminders()
        #expect(notifier.recentMessages.map(\.title) == ["Demain : Contrôle technique", "Échéance : Contrôle technique"])
    }

    @Test func goodNightHoldsRemindersBack() async throws {
        let ct = AdminDeadline(title: "CT", date: AdminTestData.day("2026-12-10"), reminderDaysBefore: 1)
        let store = try storeWith(AdminData(deadlines: [ct]))
        let clock = TestClock(iso("2026-12-09T09:15:00+01:00"))
        let notifier = DemoNotifierService()
        await controller(store: store, clock: clock, notifier: notifier, quiet: true).checkReminders()
        #expect(notifier.recentMessages.isEmpty)
        await controller(store: store, clock: clock, notifier: notifier).checkReminders()
        #expect(notifier.recentMessages.count == 1)
    }

    @Test func failedSendIsRetriedLater() async throws {
        let ct = AdminDeadline(title: "CT", date: AdminTestData.day("2027-01-08"), reminderDaysBefore: 30)
        let store = try storeWith(AdminData(deadlines: [ct]))
        let clock = TestClock(iso("2026-12-09T09:15:00+01:00"))
        let notifier = AdminFlakyNotifier()
        let admin = AdminController(store: store, clock: clock, time: time, seedsDemo: false, notifier: { notifier })
        await admin.checkReminders()
        #expect(notifier.sent.isEmpty)
        notifier.isOffline = false
        clock.advance(by: 900)
        await admin.checkReminders()
        await admin.checkReminders()
        #expect(notifier.sent.count == 1)
    }

    @Test func editsArePersisted() throws {
        let store = InMemoryLocalStore()
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let admin = controller(store: store, clock: clock, notifier: DemoNotifierService())
        var netflix = AdminTestData.subscription("Netflix", amount: 13.49, due: "2026-12-10")
        admin.save(netflix)
        netflix.amount = 15.99
        admin.save(netflix)
        admin.save(SavingsGoal(name: "Japon", target: 4_000, current: 100, targetDate: nil))
        let saved = try #require(store.load(AdminData.self, key: AdminController.dataKey))
        #expect(saved.subscriptions.map(\.amount) == [15.99])
        #expect(saved.goals.count == 1)
        admin.deleteSubscription(netflix.id)
        #expect(store.load(AdminData.self, key: AdminController.dataKey)?.subscriptions.isEmpty == true)
    }

    @Test func unreadableFileIsSetAsideBeforeAnyWrite() throws {
        let store = InMemoryLocalStore()
        try store.save("pas un objet", key: AdminController.dataKey)
        let clock = TestClock(iso("2026-12-08T10:30:00+01:00"))
        let admin = controller(store: store, clock: clock, notifier: DemoNotifierService())
        let aside = "admin-data.unreadable-20261208-103000"
        #expect(AdminController.unreadableKey(now: clock.now, time: time) == aside)
        #expect(store.load(String.self, key: aside) == "pas un objet")
        #expect(!store.contains(key: AdminController.dataKey))
        #expect(admin.data.isEmpty)
        admin.save(AdminTestData.subscription("Netflix", due: "2026-12-10"))
        #expect(store.load(String.self, key: aside) == "pas un objet")
        #expect(store.load(AdminData.self, key: AdminController.dataKey)?.subscriptions.count == 1)
    }

    @Test func simulatorShowsExamplesWithoutWritingThem() {
        let store = InMemoryLocalStore()
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let demo = AdminController(store: store, clock: clock, time: time, seedsDemo: true, notifier: { DemoNotifierService() })
        #expect(!demo.data.subscriptions.isEmpty)
        #expect(!demo.data.deadlines.isEmpty)
        #expect(!demo.data.goals.isEmpty)
        #expect(store.load(AdminData.self, key: AdminController.dataKey) == nil)
        let device = AdminController(store: store, clock: clock, time: time, seedsDemo: false, notifier: { DemoNotifierService() })
        #expect(device.data.isEmpty)
    }

    @Test func servicesExposeTheAdminDomain() {
        let services = AppServices(environment: .preview())
        #expect(services.schoolHolidays.mode == .demo)
        #expect(!services.admin.data.isEmpty)
        #expect(ServiceDomain.schoolHolidays.label == "Vacances scolaires")
    }
}

@MainActor
struct LiveSchoolHolidayServiceTests {
    private let time = TimeContext.paris

    @Test func fetchesOnceAWeekAndKeepsTheCache() async {
        let transport = StubTransport { _ in (200, SchoolHolidayFixtures.zoneC) }
        let store = InMemoryLocalStore()
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let service = LiveSchoolHolidayService(transport: transport, clock: clock, time: time, store: store)
        #expect(service.status == .idle)
        await service.refreshIfNeeded(zone: "Zone C")
        #expect(transport.callCount == 1)
        #expect(service.holidays.count == 11)
        #expect(service.status == .loaded)
        #expect(service.health == .ok)

        clock.advance(by: 3 * 86_400)
        await service.refreshIfNeeded(zone: "Zone C")
        #expect(transport.callCount == 1)

        let relaunched = LiveSchoolHolidayService(transport: transport, clock: clock, time: time, store: store)
        #expect(relaunched.holidays.count == 11)
        await relaunched.refreshIfNeeded(zone: "Zone C")
        #expect(transport.callCount == 1)

        clock.advance(by: 4 * 86_400)
        await relaunched.refreshIfNeeded(zone: "Zone C")
        #expect(transport.callCount == 2)
    }

    @Test func changingZoneReplacesTheCalendar() async {
        let transport = StubTransport { request in
            let isZoneA = request.url?.absoluteString.contains("Zone%20A") == true
            return (200, isZoneA ? SchoolHolidayFixtures.zoneA : SchoolHolidayFixtures.zoneC)
        }
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let service = LiveSchoolHolidayService(transport: transport, clock: clock, time: time, store: InMemoryLocalStore())
        await service.refreshIfNeeded(zone: "Zone C")
        await service.refreshIfNeeded(zone: "Zone A")
        #expect(transport.callCount == 2)
        #expect(service.holidays.count == 3)
        #expect(service.holidays.allSatisfy { $0.zone == "Zone A" })
    }

    @Test func failureKeepsTheLastCalendarAndWaits() async {
        let transport = StubTransport { _ in (200, SchoolHolidayFixtures.zoneC) }
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let service = LiveSchoolHolidayService(transport: transport, clock: clock, time: time, store: InMemoryLocalStore())
        await service.refreshIfNeeded(zone: "Zone C")
        transport.respond { _ in (503, "indisponible") }
        clock.advance(by: 8 * 86_400)
        await service.refreshIfNeeded(zone: "Zone C")
        #expect(service.holidays.count == 11)
        #expect(service.status == .stale(HTTPError.status(503, nil).errorDescription!))
        #expect(service.health != .ok)
        clock.advance(by: 3600)
        await service.refreshIfNeeded(zone: "Zone C")
        #expect(transport.callCount == 2)
    }

    @Test func failedAttemptBeforeRelaunchIsNotAnEndlessSkeleton() async {
        let store = InMemoryLocalStore()
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let first = LiveSchoolHolidayService(transport: StubTransport { _ in (500, "") }, clock: clock, time: time, store: store)
        await first.refreshIfNeeded(zone: "Zone C")
        let relaunched = LiveSchoolHolidayService(transport: StubTransport { _ in (500, "") }, clock: clock, time: time, store: store)
        #expect(relaunched.status == .failed(LiveSchoolHolidayService.waitingMessage))
        #expect(relaunched.health != .ok)
    }

    @Test func firstFailureIsReported() async {
        let transport = StubTransport { _ in (200, "<html>maintenance</html>") }
        let clock = TestClock(iso("2026-12-08T10:00:00+01:00"))
        let service = LiveSchoolHolidayService(transport: transport, clock: clock, time: time, store: InMemoryLocalStore())
        await service.refreshIfNeeded(zone: "Zone C")
        #expect(service.holidays.isEmpty)
        guard case .failed = service.status else {
            Issue.record("Échec attendu : \(service.status)")
            return
        }
    }

    @Test func demoFollowsTheZone() async {
        let demo = DemoSchoolHolidayService(time: time, zone: "Zone C")
        let status = SchoolHolidayRules.status(demo.holidays, zone: "Zone C", now: iso("2026-12-08T10:00:00+01:00"), time: time)
        #expect(status.holiday?.name == "Vacances de Noël")
        await demo.refreshIfNeeded(zone: "Zone B")
        #expect(demo.holidays.allSatisfy { $0.zone == "Zone B" })
    }
}

@MainActor
private final class AdminFlakyNotifier: NotifierService {
    let mode = ServiceMode.live
    let health = ServiceHealth.ok
    var recentMessages: [PushMessage] { sent }
    var isOffline = true
    private(set) var sent: [PushMessage] = []

    func send(_ message: PushMessage) async throws {
        if isOffline { throw HTTPError.offline }
        sent.append(message)
    }
}
