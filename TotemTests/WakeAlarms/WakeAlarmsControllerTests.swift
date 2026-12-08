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
