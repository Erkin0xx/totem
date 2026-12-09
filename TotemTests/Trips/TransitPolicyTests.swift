import Foundation
import Testing
@testable import Totem

struct TransitPolicyTests {
    let now = TisseoFixtures.now

    private func at(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }

    // MARK: Visibilité

    private let shown = TransitVisibility(isAppActive: true, isPageShown: true, hasCoveringScreen: false,
                                          isBlackout: false, isGoodNight: false)

    @Test func refreshesOnlyWhenReallyOnScreen() {
        #expect(TransitPolicy.isVisible(shown))
        var other = shown
        other.isPageShown = false
        #expect(!TransitPolicy.isVisible(other))
    }

    @Test func neverUnderAScreenInGoodNightAbsenceOrBackground() {
        var covered = shown
        covered.hasCoveringScreen = true
        #expect(!TransitPolicy.isVisible(covered))
        var night = shown
        night.isGoodNight = true
        #expect(!TransitPolicy.isVisible(night))
        var absent = shown
        absent.isBlackout = true
        #expect(!TransitPolicy.isVisible(absent))
        var background = shown
        background.isAppActive = false
        #expect(!TransitPolicy.isVisible(background))
    }

    // MARK: Cadence

    @Test func firstCallFetchesEverything() {
        let plan = TransitFetchPlanner.plan(now: now, state: TransitFetchState(), refreshSeconds: 45)
        #expect(plan.schedules && plan.messages)
    }

    @Test func schedulesFollowTheChosenInterval() {
        let state = TransitFetchState(lastSchedules: now, lastMessages: now)
        let early = TransitFetchPlanner.plan(now: at(44), state: state, refreshSeconds: 45)
        #expect(early.isEmpty)
        #expect(early.nextDue == at(45))
        let due = TransitFetchPlanner.plan(now: at(45), state: state, refreshSeconds: 45)
        #expect(due.schedules && !due.messages)
    }

    @Test func intervalIsClampedBetween30And60Seconds() {
        let state = TransitFetchState(lastSchedules: now, lastMessages: now)
        #expect(TransitFetchPlanner.plan(now: at(29), state: state, refreshSeconds: 5).isEmpty)
        #expect(TransitFetchPlanner.plan(now: at(30), state: state, refreshSeconds: 5).schedules)
        #expect(TransitFetchPlanner.plan(now: at(59), state: state, refreshSeconds: 600).isEmpty)
        #expect(TransitFetchPlanner.plan(now: at(60), state: state, refreshSeconds: 600).schedules)
    }

    @Test func homeCardSlowsTheCadenceToTwoMinutes() {
        let state = TransitFetchState(lastSchedules: now, lastMessages: now)
        let home = TransitPolicy.homeInterval
        #expect(TransitFetchPlanner.plan(now: at(119), state: state, refreshSeconds: 45, minimumInterval: home).isEmpty)
        #expect(TransitFetchPlanner.plan(now: at(120), state: state, refreshSeconds: 45, minimumInterval: home).schedules)
        // Un minimum plus court que la cadence de la page ne l'accélère pas.
        #expect(TransitFetchPlanner.plan(now: at(40), state: state, refreshSeconds: 45, minimumInterval: 10).isEmpty)
    }

    @Test func expirationDelaysButAtMostTwoMinutes() {
        var state = TransitFetchState(lastSchedules: now, lastMessages: now)
        state.schedulesExpireAt = at(90)
        #expect(TransitFetchPlanner.plan(now: at(60), state: state, refreshSeconds: 45).nextDue == at(90))
        state.schedulesExpireAt = at(3600)
        #expect(TransitFetchPlanner.plan(now: at(119), state: state, refreshSeconds: 45).isEmpty)
        #expect(TransitFetchPlanner.plan(now: at(120), state: state, refreshSeconds: 45).schedules)
        state.schedulesExpireAt = at(10)
        #expect(TransitFetchPlanner.plan(now: at(45), state: state, refreshSeconds: 45).schedules)
    }

    @Test func messagesEveryFiveMinutes() {
        let state = TransitFetchState(lastSchedules: now, lastMessages: now)
        #expect(!TransitFetchPlanner.plan(now: at(299), state: state, refreshSeconds: 45).messages)
        #expect(TransitFetchPlanner.plan(now: at(300), state: state, refreshSeconds: 45).messages)
    }

    @Test func failuresBackOff() {
        #expect(TransitPolicy.backoff(failures: 0) == 0)
        #expect(TransitPolicy.backoff(failures: 1) == 60)
        #expect(TransitPolicy.backoff(failures: 2) == 120)
        #expect(TransitPolicy.backoff(failures: 4) == 480)
        #expect(TransitPolicy.backoff(failures: 30) == 480)
        let state = TransitFetchState(consecutiveFailures: 2, lastFailure: now)
        let waiting = TransitFetchPlanner.plan(now: at(100), state: state, refreshSeconds: 45)
        #expect(waiting.isEmpty)
        #expect(waiting.nextDue == at(120))
        #expect(!TransitFetchPlanner.plan(now: at(120), state: state, refreshSeconds: 45).isEmpty)
    }

    @Test func forceSkipsTheIntervalButNotAFreshFailure() {
        let state = TransitFetchState(lastSchedules: now, lastMessages: now)
        #expect(TransitFetchPlanner.plan(now: at(5), state: state, refreshSeconds: 45, force: true).schedules)
        let failed = TransitFetchState(lastSchedules: now, lastMessages: now, consecutiveFailures: 3, lastFailure: now)
        #expect(TransitFetchPlanner.plan(now: at(5), state: failed, refreshSeconds: 45, force: true).isEmpty)
        #expect(TransitFetchPlanner.plan(now: at(10), state: failed, refreshSeconds: 45, force: true).schedules)
    }

    // MARK: Budget

    @Test func ledgerRollsEachDayButNotBackwards() {
        let today = TimeContext.paris.startOfDay(now)
        var ledger = TransitRequestLedger()
        ledger.roll(today: today)
        ledger.requests = TransitPolicy.dailyRequestCap
        #expect(!ledger.hasBudget)
        ledger.roll(today: today)
        #expect(ledger.requests == TransitPolicy.dailyRequestCap)
        ledger.roll(today: TimeContext.paris.startOfDay(now, offsetDays: -1))
        #expect(!ledger.hasBudget)
        ledger.roll(today: TimeContext.paris.startOfDay(now, offsetDays: 1))
        #expect(ledger.requests == 0)
        #expect(ledger.hasBudget)
    }

    // MARK: Temps de trajet

    @Test func travelTimesRefreshEveryTenMinutesOrWhenDestinationsChange() {
        let limoges = WazeDestination(name: "Limoges", coordinates: Coordinates(latitude: 45.83, longitude: 1.26))
        let office = WazeDestination(name: "Bureau", coordinates: Coordinates(latitude: 43.56, longitude: 1.47))
        let done = TravelTimeRound(lastRound: now, attemptedIds: [limoges.id])
        #expect(!TravelTimePolicy.isDue(now: now, round: TravelTimeRound(), destinations: []))
        #expect(TravelTimePolicy.isDue(now: now, round: TravelTimeRound(), destinations: [limoges]))
        #expect(!TravelTimePolicy.isDue(now: at(599), round: done, destinations: [limoges]))
        #expect(TravelTimePolicy.isDue(now: at(600), round: done, destinations: [limoges]))
        #expect(TravelTimePolicy.isDue(now: at(10), round: done, destinations: [limoges, office]))
    }

    @Test func travelTimesWaitTwoFiveThenTenMinutesAfterFailures() {
        let limoges = WazeDestination(name: "Limoges", coordinates: Coordinates(latitude: 45.83, longitude: 1.26))
        let office = WazeDestination(name: "Bureau", coordinates: Coordinates(latitude: 43.56, longitude: 1.47))
        #expect(TravelTimePolicy.retryDelay(failures: 0) == 0)
        #expect(TravelTimePolicy.retryDelay(failures: 1) == 120)
        #expect(TravelTimePolicy.retryDelay(failures: 2) == 300)
        #expect(TravelTimePolicy.retryDelay(failures: 3) == 600)
        #expect(TravelTimePolicy.retryDelay(failures: 9) == 600)
        // Une destination tentée en vain compte comme tentée : pas de nouvel essai immédiat.
        var failed = TravelTimeRound(lastRound: now, attemptedIds: [limoges.id], consecutiveFailures: 1)
        #expect(!TravelTimePolicy.isDue(now: at(119), round: failed, destinations: [limoges]))
        #expect(!TravelTimePolicy.isDue(now: at(60), round: failed, destinations: [limoges, office]))
        #expect(TravelTimePolicy.isDue(now: at(120), round: failed, destinations: [limoges]))
        failed.consecutiveFailures = 2
        #expect(!TravelTimePolicy.isDue(now: at(299), round: failed, destinations: [limoges]))
        #expect(TravelTimePolicy.isDue(now: at(300), round: failed, destinations: [limoges]))
    }

    @Test func travelTimeTexts() {
        #expect(TravelTimeFormat.duration(20) == "1 min")
        #expect(TravelTimeFormat.duration(12 * 60 + 20) == "12 min")
        #expect(TravelTimeFormat.duration(65 * 60) == "1 h 05")
        #expect(TravelTimeFormat.duration(3 * 3600) == "3 h")
        #expect(TravelTimeFormat.arrival(25 * 60, now: now, format: FrenchFormat(time: .paris)) == "arrivée 8:25")
        #expect(TravelTimeFormat.distance(830) == "850 m")
        #expect(TravelTimeFormat.distance(287_400) == "287 km")
    }

    @Test func travelTimeCaptionSaysWhenTheEstimateIsOld() {
        let format = FrenchFormat(time: .paris)
        let estimate = TravelEstimate(destinationId: UUID(), seconds: 25 * 60, distanceMeters: nil, computedAt: now)
        #expect(TravelTimeFormat.caption(estimate, now: now.addingTimeInterval(600), format: format) == "arrivée 8:35")
        #expect(TravelTimeFormat.caption(estimate, now: now.addingTimeInterval(TravelTimePolicy.staleAfter + 60),
                                         format: format) == "calculé à 8:00")
    }

    @Test func travelTimeCaptionTurnsStaleOnlyPastTheLimit() {
        let format = FrenchFormat(time: .paris)
        let estimate = TravelEstimate(destinationId: UUID(), seconds: 25 * 60, distanceMeters: nil, computedAt: now)
        let limit = now.addingTimeInterval(TravelTimePolicy.staleAfter)
        #expect(TravelTimeFormat.caption(estimate, now: limit, format: format) == "arrivée \(format.clock(limit.addingTimeInterval(25 * 60)))")
        #expect(TravelTimeFormat.caption(estimate, now: limit.addingTimeInterval(1), format: format) == "calculé à 8:00")
    }

    @Test func travelTimeCaptionNamesTheDayOfAnOldEstimate() {
        let format = FrenchFormat(time: .paris)
        let estimate = TravelEstimate(destinationId: UUID(), seconds: 25 * 60, distanceMeters: nil, computedAt: now)
        #expect(TravelTimeFormat.caption(estimate, now: now.addingTimeInterval(86_400), format: format)
                == "calculé hier à 8:00")
        #expect(TravelTimeFormat.caption(estimate, now: now.addingTimeInterval(3 * 86_400), format: format)
                == "calculé le \(format.dayMonth(now)) à 8:00")
    }
}

struct TransitSettingsRulesTests {
    let esquirol = TransitStop(id: "stop_area:SA_1033", name: "Esquirol")
    let arenes = TisseoFixtures.arenes
    let basso = TransitStop(id: "stop_area:SA_206", name: "Basso Cambo")

    @Test func searchNeedsThreeCharacters() {
        #expect(TransitSettingsRules.searchTerm("  je ") == nil)
        #expect(TransitSettingsRules.searchTerm(" jea ") == "jea")
        #expect(TransitSettingsRules.searchTerm("Jean Jaurès") == "Jean Jaurès")
    }

    @Test func atMostTwoStopsWithoutDuplicates() {
        var stops = TransitSettingsRules.adding(esquirol, to: [])
        stops = TransitSettingsRules.adding(esquirol, to: stops)
        #expect(stops.map(\.stop.id) == [esquirol.id])
        stops = TransitSettingsRules.adding(arenes, to: stops)
        #expect(!TransitSettingsRules.canAddStop(stops))
        stops = TransitSettingsRules.adding(basso, to: stops)
        #expect(stops.map(\.stop.name) == ["Esquirol", "Arènes"])
    }

    @Test func demoStopsOnlyInDemo() {
        let demo = DemoTransitData.stops[0]
        #expect(TransitSettingsRules.adding(demo, to: []).isEmpty)
        #expect(TransitSettingsRules.adding(demo, to: [], allowsDemo: true).count == 1)
        #expect(!TransitSettingsRules.isRealStop(demo))
        #expect(!TransitSettingsRules.isRealStop(TransitStop(id: "", name: "Vide")))
        let mixed = [TransitStopChoice(stop: demo), TransitStopChoice(stop: esquirol)]
        #expect(TransitSettingsRules.usableStops(mixed).map(\.stop.id) == [esquirol.id])
    }

    @Test func togglingRoutes() {
        let route = TransitRoute(line: TisseoFixtures.lineA, destinationId: "stop_area:SA_206", destinationName: "Basso Cambo")
        var stops = [TransitStopChoice(stop: arenes), TransitStopChoice(stop: esquirol)]
        stops = TransitSettingsRules.toggling(route, at: arenes.id, in: stops)
        #expect(stops[0].routes == [route])
        #expect(stops[1].routes.isEmpty)
        stops = TransitSettingsRules.toggling(route, at: arenes.id, in: stops)
        #expect(stops[0].routes.isEmpty)
    }

    @Test func refreshIsClamped() {
        #expect(TransitSettingsRules.clampedRefresh(10) == 30)
        #expect(TransitSettingsRules.clampedRefresh(45) == 45)
        #expect(TransitSettingsRules.clampedRefresh(120) == 60)
    }

    @Test func keyValidation() {
        #expect(TransitSettingsRules.normalizedKey("  a1b2c3d4-e5f6-7890  \n") == "a1b2c3d4-e5f6-7890")
        #expect(TransitSettingsRules.normalizedKey("court") == nil)
        #expect(TransitSettingsRules.normalizedKey("abcd efgh ijkl") == nil)
        #expect(TransitSettingsRules.normalizedKey("   ") == nil)
    }

    @Test func settingsDecodeTolerantly() throws {
        let decoded = try JSONDecoder().decode(TripsSettings.self, from: Data(#"{"refreshSeconds": 5}"#.utf8))
        #expect(decoded.stops.isEmpty)
        #expect(decoded.refreshSeconds == 30)
        let empty = try JSONDecoder().decode(TripsSettings.self, from: Data("{}".utf8))
        #expect(empty.refreshSeconds == TransitPolicy.defaultRefreshSeconds)
        var settings = TripsSettings()
        settings.stops = [TransitStopChoice(stop: esquirol, routes: [
            TransitRoute(line: TisseoFixtures.lineA, destinationId: "stop_area:SA_206", destinationName: "Basso Cambo"),
        ])]
        let roundTrip = try JSONDecoder().decode(TripsSettings.self, from: JSONEncoder().encode(settings))
        #expect(roundTrip == settings)
        let whole = try JSONDecoder().decode(TotemSettings.self, from: Data("{}".utf8))
        #expect(whole.trips == TripsSettings())
    }
}
