import Foundation
import Testing
@testable import Totem

@MainActor
final class CountingAlarm: KitchenAlarm {
    var plays = 0
    func play() { plays += 1 }
}

@MainActor
struct KitchenTimerCenterTests {
    let clock = TestClock(iso("2026-12-06T19:00:00Z"))
    let store = InMemoryLocalStore()

    func makeServices() -> AppServices {
        let environment = ServiceEnvironment(clock: clock, time: .paris, secrets: InMemorySecretStore(), store: store,
                                             http: URLSessionTransport(), defaultMode: .demo)
        let services = AppServices(environment: environment)
        services.settings.value.hue.kitchenLightId = "demo-suspension"
        return services
    }

    @Test func parallelNamedTimersCountDownOnTheInjectedClock() {
        let services = makeServices()
        let center = services.kitchenTimers!
        let rice = center.start(name: "Riz", duration: 660)
        let pasta = center.start(services.settings.value.kitchen.timerPresets[1])
        #expect(center.timers.map(\.name) == ["Riz", "Pâtes"])
        clock.advance(by: 60)
        #expect(center.timers.first { $0.id == rice.id }?.remaining(at: clock.now) == 600)
        #expect(center.timers.first { $0.id == pasta.id }?.remaining(at: clock.now) == 480)
    }

    @Test func finishingRingsBlinksAndNotifies() async {
        let services = makeServices()
        let center = services.kitchenTimers!
        let alarm = CountingAlarm()
        center.alarm = alarm
        let timer = center.start(name: "Œufs", duration: 360)
        clock.advance(by: 359)
        center.tick()
        #expect(!center.isRinging(timer.id))
        #expect(alarm.plays == 0)
        clock.advance(by: 1)
        center.tick()
        #expect(center.isRinging(timer.id))
        #expect(alarm.plays == 1)
        #expect(center.history.first?.outcome == .finished)
        for _ in 0..<50 where services.notifier.recentMessages.isEmpty { await Task.yield() }
        #expect(services.notifier.recentMessages.first?.title == "Minuteur terminé")
        #expect(services.notifier.recentMessages.first?.body == "Œufs : c'est prêt.")

        clock.advance(by: 5)
        center.tick()
        #expect(alarm.plays == 2)
        center.stop(timer.id)
        #expect(center.timers.isEmpty)
        #expect(center.history.count == 1)
        clock.advance(by: 5)
        center.tick()
        #expect(alarm.plays == 2)
    }

    @Test func alarmStopsRepeatingAfterTwoMinutes() {
        let services = makeServices()
        let center = services.kitchenTimers!
        let alarm = CountingAlarm()
        center.alarm = alarm
        center.start(name: "Thé", duration: 60)
        clock.advance(by: 60)
        center.tick()
        clock.advance(by: 125)
        center.tick()
        let plays = alarm.plays
        clock.advance(by: 10)
        center.tick()
        #expect(alarm.plays == plays)
        #expect(center.timers.count == 1)
    }

    @Test func localNotificationFollowsTheTimer() async {
        let services = makeServices()
        let center = services.kitchenTimers!
        let notifications = services.localNotifications as? DemoLocalNotificationService
        let timer = center.start(name: "Poulet", duration: 1500)
        let id = "kitchen-timer-\(timer.id.uuidString)"
        await center.notificationsSettled()
        #expect(notifications?.scheduled[id] == clock.now.addingTimeInterval(1500))
        center.pause(timer.id)
        await center.notificationsSettled()
        #expect(notifications?.scheduled[id] == nil)
        clock.advance(by: 100)
        center.resume(timer.id)
        await center.notificationsSettled()
        #expect(notifications?.scheduled[id] == clock.now.addingTimeInterval(1500))
        center.stop(timer.id)
        await center.notificationsSettled()
        #expect(notifications?.scheduled[id] == nil)
        #expect(center.history.first?.outcome == .cancelled)
    }

    @Test func stoppingRightAfterStartingLeavesNoNotification() async {
        let services = makeServices()
        let center = services.kitchenTimers!
        let notifications = services.localNotifications as? DemoLocalNotificationService
        let timer = center.start(name: "Riz", duration: 660)
        center.stop(timer.id)
        let paused = center.start(name: "Pâtes", duration: 540)
        center.pause(paused.id)
        await center.notificationsSettled()
        #expect(notifications?.scheduled.isEmpty == true)
    }

    @Test func pausedTimerDoesNotFinish() {
        let services = makeServices()
        let center = services.kitchenTimers!
        center.alarm = CountingAlarm()
        let timer = center.start(name: "Riz", duration: 60)
        center.pause(timer.id)
        clock.advance(by: 3600)
        center.tick()
        #expect(!center.isRinging(timer.id))
        #expect(center.timers.first?.remaining(at: clock.now) == 60)
    }

    @Test func extendingARingingTimerRestartsIt() {
        let services = makeServices()
        let center = services.kitchenTimers!
        center.alarm = CountingAlarm()
        let timer = center.start(name: "Pâtes", duration: 60)
        clock.advance(by: 60)
        center.tick()
        center.extend(timer.id, by: 60)
        #expect(!center.isRinging(timer.id))
        #expect(center.timers.first?.remaining(at: clock.now) == 60)
    }

    @Test func timersSurviveARelaunchAndStaleOnesAreFiled() {
        let first = makeServices()
        first.kitchenTimers.start(name: "Long", duration: 3600)
        first.kitchenTimers.start(name: "Court", duration: 60)
        clock.advance(by: 600)
        let relaunched = makeServices()
        relaunched.kitchenTimers.alarm = CountingAlarm()
        relaunched.kitchenTimers.start()
        relaunched.kitchenTimers.stop()
        #expect(relaunched.kitchenTimers.timers.map(\.name) == ["Long"])
        #expect(relaunched.kitchenTimers.history.first?.name == "Court")
    }
}
