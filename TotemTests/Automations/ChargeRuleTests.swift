import Foundation
import Testing
@testable import Totem

struct ChargeRuleTests {
    let now = iso("2026-12-07T12:00:00+01:00")
    var settings: AutomationSettings = {
        var settings = AutomationSettings()
        settings.batteryManagementEnabled = true
        return settings
    }()

    private func decide(_ level: Int?, plugged: Bool?, plug: PlugStatus, state: inout ChargeState,
                        at date: Date? = nil, settings: AutomationSettings? = nil) -> ChargeDecision {
        ChargeRule.decide(levelPercent: level, isPluggedIn: plugged, plug: plug, settings: settings ?? self.settings,
                          state: &state, now: date ?? now)
    }

    @Test func cutsAtTheHighThresholdAndPowersAtTheLowOne() {
        var state = ChargeState()
        #expect(decide(80, plugged: true, plug: .ready(isOn: true), state: &state) == .setPlug(on: false))
        #expect(state.pendingOn == false)
        var low = ChargeState()
        #expect(decide(30, plugged: false, plug: .ready(isOn: false), state: &low) == .setPlug(on: true))
    }

    @Test func hysteresisLeavesThePlugAloneBetweenThresholds() {
        for level in [35, 50, 75] {
            var state = ChargeState()
            #expect(decide(level, plugged: true, plug: .ready(isOn: true), state: &state) == .none)
            #expect(decide(level, plugged: false, plug: .ready(isOn: false), state: &state) == .none)
        }
        var full = ChargeState()
        #expect(decide(100, plugged: false, plug: .ready(isOn: false), state: &full) == .none)
    }

    @Test func disabledOrUnreadableBatteryDoesNothing() {
        var state = ChargeState()
        var off = settings
        off.batteryManagementEnabled = false
        #expect(decide(90, plugged: true, plug: .ready(isOn: true), state: &state, settings: off) == .none)
        #expect(decide(nil, plugged: true, plug: .ready(isOn: true), state: &state) == .none)
        #expect(decide(90, plugged: nil, plug: .ready(isOn: true), state: &state) == .none)
    }

    @Test func aCommandIsCheckedAgainstTheChargingState() {
        var state = ChargeState()
        _ = decide(80, plugged: true, plug: .ready(isOn: true), state: &state)
        // Toujours branché deux minutes plus tard : on attend encore.
        #expect(decide(80, plugged: true, plug: .ready(isOn: false), state: &state, at: now.addingTimeInterval(120)) == .none)
        // Trois minutes : l'iPad n'a pas suivi.
        #expect(decide(80, plugged: true, plug: .ready(isOn: false), state: &state, at: now.addingTimeInterval(180)) == .alert(.noReaction))
        #expect(state.pendingOn == nil)
    }

    @Test func aFollowedCommandClearsThePending() {
        var state = ChargeState()
        _ = decide(80, plugged: true, plug: .ready(isOn: true), state: &state)
        #expect(decide(80, plugged: false, plug: .ready(isOn: false), state: &state, at: now.addingTimeInterval(60)) == .none)
        #expect(state.pendingOn == nil)
        #expect(decide(55, plugged: false, plug: .ready(isOn: false), state: &state, at: now.addingTimeInterval(3600)) == .none)
    }

    @Test func unreachablePlugAlertsAfterGraceThenEverySixHours() {
        var state = ChargeState()
        let plug = PlugStatus.unavailable("Prise injoignable")
        #expect(decide(85, plugged: true, plug: plug, state: &state) == .none)
        #expect(decide(85, plugged: true, plug: plug, state: &state, at: now.addingTimeInterval(120)) == .none)
        #expect(decide(85, plugged: true, plug: plug, state: &state, at: now.addingTimeInterval(180)) == .alert(.plugUnreachable))
        #expect(decide(85, plugged: true, plug: plug, state: &state, at: now.addingTimeInterval(240)) == .none)
        #expect(decide(85, plugged: true, plug: plug, state: &state, at: now.addingTimeInterval(180 + 6 * 3600)) == .alert(.plugUnreachable))
    }

    @Test func plugBackWithinGraceSendsNothing() {
        var state = ChargeState()
        #expect(decide(85, plugged: true, plug: .unavailable("x"), state: &state) == .none)
        #expect(decide(85, plugged: true, plug: .ready(isOn: true), state: &state, at: now.addingTimeInterval(60)) == .setPlug(on: false))
        #expect(decide(85, plugged: false, plug: .ready(isOn: false), state: &state, at: now.addingTimeInterval(120)) == .none)
        #expect(state.unreachableSince == nil)
        #expect(state.lastAlert == nil)
    }

    @Test func noPlugChosenNeverAlerts() {
        var state = ChargeState()
        #expect(decide(20, plugged: false, plug: .notConfigured, state: &state) == .none)
        #expect(decide(90, plugged: true, plug: .notConfigured, state: &state, at: now.addingTimeInterval(3600)) == .none)
    }

    @Test func unreachableIsFineWhenNothingNeedsToChange() {
        var state = ChargeState()
        #expect(decide(85, plugged: false, plug: .unavailable("x"), state: &state) == .none)
        #expect(decide(25, plugged: true, plug: .unavailable("x"), state: &state) == .none)
        #expect(decide(60, plugged: true, plug: .unavailable("x"), state: &state) == .none)
    }

    /// Il faut deux tics de suite : une coupure brève (scène de la pièce de la prise) n'alerte pas.
    @Test func plugOnButNotCharging() {
        var state = ChargeState()
        #expect(decide(25, plugged: false, plug: .ready(isOn: true), state: &state) == .none)
        #expect(decide(25, plugged: false, plug: .ready(isOn: true), state: &state) == .alert(.notCharging))
    }

    @Test func aSingleNotChargingTickBetweenTwoChargingOnesDoesNotAlert() {
        var state = ChargeState()
        #expect(decide(25, plugged: false, plug: .ready(isOn: true), state: &state) == .none)
        #expect(decide(25, plugged: true, plug: .ready(isOn: true), state: &state) == .none)
        #expect(decide(25, plugged: false, plug: .ready(isOn: true), state: &state) == .none)
        #expect(state.notChargingTicks == 1)
    }

    @Test func repeatedFailedCommandsAlertAfterGrace() {
        var state = ChargeState()
        _ = decide(80, plugged: true, plug: .ready(isOn: true), state: &state)
        #expect(ChargeRule.commandFailed(state: &state, now: now) == .none)
        #expect(state.pendingOn == nil)
        _ = decide(80, plugged: true, plug: .ready(isOn: true), state: &state, at: now.addingTimeInterval(180))
        #expect(ChargeRule.commandFailed(state: &state, now: now.addingTimeInterval(180)) == .alert(.plugUnreachable))
    }

    @Test func startThresholdStaysBelowStop() {
        var tight = settings
        tight.chargeStopPercent = 60
        tight.chargeStartPercent = 60
        var state = ChargeState()
        #expect(decide(58, plugged: false, plug: .ready(isOn: false), state: &state, settings: tight) == .none)
        #expect(decide(55, plugged: false, plug: .ready(isOn: false), state: &state, settings: tight) == .setPlug(on: true))
    }

    @Test func percentFromUIKitLevels() {
        #expect(ChargeRule.percent(nil) == nil)
        #expect(ChargeRule.percent(-1) == nil)
        #expect(ChargeRule.percent(0.8) == 80)
        #expect(ChargeRule.percent(0.3) == 30)
        #expect(ChargeRule.percent(1) == 100)
    }
}
