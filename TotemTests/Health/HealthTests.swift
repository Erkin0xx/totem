import Foundation
import Testing
@testable import Totem

/// Faux HealthKit : des échantillons datés, sommés comme `HKQuery.predicateForSamples(..., .strictStartDate)`
/// (début dans l'intervalle, fin exclue).
final class FakeHealthProvider: HealthDataProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [(HealthMetric, Date, Double)]
    private var calls = 0
    private var authorizations = 0
    var available = true
    var failure: (any Error)?

    init(_ samples: [(HealthMetric, String, Double)] = []) {
        self.samples = samples.map { ($0.0, iso($0.1), $0.2) }
    }

    var callCount: Int { lock.withLock { calls } }
    var authorizationCount: Int { lock.withLock { authorizations } }

    func add(_ metric: HealthMetric, _ date: String, _ value: Double) {
        lock.withLock { samples.append((metric, iso(date), value)) }
    }

    func isAvailable() -> Bool { available }

    func requestAuthorization() async throws {
        lock.withLock { authorizations += 1 }
    }

    /// Un appel par mesure, comme la requête de collection de HealthKit.
    func dailyTotals(_ metric: HealthMetric, days: [DateInterval]) async throws -> [Double?] {
        let failure = lock.withLock { () -> (any Error)? in
            calls += 1
            return self.failure
        }
        if let failure { throw failure }
        return lock.withLock {
            days.map { interval in
                let values = samples.filter { $0.0 == metric && $0.1 >= interval.start && $0.1 < interval.end }.map(\.2)
                return values.isEmpty ? nil : values.reduce(0, +)
            }
        }
    }
}

struct HealthRulesTests {
    let time = TimeContext.paris

    @Test func weekStartsOnMondayInParis() {
        // Mardi 8 décembre 2026, 10 h à Paris.
        let days = HealthRules.weekDays(now: iso("2026-12-08T10:00:00+01:00"), time: time)
        #expect(days.map(\.start) == [iso("2026-12-07T00:00:00+01:00"), iso("2026-12-08T00:00:00+01:00")])
        #expect(days.last?.end == iso("2026-12-09T00:00:00+01:00"))
    }

    @Test func mondayAndSundayBounds() {
        #expect(HealthRules.weekDays(now: iso("2026-12-07T00:05:00+01:00"), time: time).count == 1)
        let sunday = HealthRules.weekDays(now: iso("2026-12-13T23:59:00+01:00"), time: time)
        #expect(sunday.count == 7)
        #expect(sunday.first?.start == iso("2026-12-07T00:00:00+01:00"))
        // 23 h 30 UTC le dimanche est déjà lundi à Paris : nouvelle semaine.
        #expect(HealthRules.weekDays(now: iso("2026-12-13T23:30:00Z"), time: time).count == 1)
    }

    @Test func daylightSavingDayLasts23Hours() {
        let days = HealthRules.weekDays(now: iso("2026-03-29T22:30:00+02:00"), time: time)
        #expect(days.count == 7)
        let sunday = days[6]
        #expect(sunday.start == iso("2026-03-29T00:00:00+01:00"))
        #expect(sunday.duration == 23 * 3600)
    }

    @Test func summaryAveragesFinishedDaysOnly() {
        let days = HealthRules.weekDays(now: iso("2026-12-09T12:00:00+01:00"), time: time)
        let summary = HealthRules.summary(days: days, totals: [
            .steps: [8000, 6000, 1000],
            .dietaryEnergy: [2000, nil, 600],
            .activeEnergy: [-5, .infinity, 120],
        ], now: iso("2026-12-09T12:00:00+01:00"))
        #expect(summary.today(now: iso("2026-12-09T12:00:00+01:00"), time: time)?.steps == 1000)
        #expect(summary.weekTotal(.steps) == 15_000)
        #expect(summary.weekAverage(.steps) == 7000)
        #expect(summary.weekTotal(.dietaryEnergy) == 2600)
        #expect(summary.weekAverage(.dietaryEnergy) == 2000)
        #expect(summary.days.map(\.activeKcal) == [nil, nil, 120])
        #expect(summary.weekAverage(.activeEnergy) == nil)
    }

    @Test func yesterdaysSummaryHasNoToday() {
        let days = HealthRules.weekDays(now: iso("2026-12-09T23:50:00+01:00"), time: time)
        let summary = HealthRules.summary(days: days, totals: [.steps: [8000, 6000, 9000]], now: iso("2026-12-09T23:50:00+01:00"))
        #expect(summary.today(now: iso("2026-12-09T23:59:00+01:00"), time: time)?.steps == 9000)
        // Jeudi 0 h 10, pas encore relu : les 9 000 pas de mercredi ne sont pas ceux du jour.
        #expect(summary.today(now: iso("2026-12-10T00:10:00+01:00"), time: time) == nil)
        #expect(HealthSummary(days: [], updatedAt: .now).today(now: .now, time: time) == nil)
    }

    @Test func missingTotalsStayMissing() {
        let days = HealthRules.weekDays(now: iso("2026-12-08T12:00:00+01:00"), time: time)
        let summary = HealthRules.summary(days: days, totals: [.steps: [0]], now: .now)
        #expect(summary.days.first?.steps == 0)
        #expect(summary.days.first?.consumedKcal == nil)
        #expect(summary.weekTotal(.dietaryEnergy) == nil)
    }

    @Test func refreshDue() {
        let read = iso("2026-12-08T10:00:00+01:00")
        #expect(HealthRules.isRefreshDue(lastRead: nil, now: read, time: time, force: false))
        #expect(!HealthRules.isRefreshDue(lastRead: read, now: read.addingTimeInterval(300), time: time, force: false))
        #expect(HealthRules.isRefreshDue(lastRead: read, now: read.addingTimeInterval(300), time: time, force: true))
        #expect(HealthRules.isRefreshDue(lastRead: read, now: read.addingTimeInterval(600), time: time, force: false))
        // Minuit passé : nouvelle journée, nouvelle lecture.
        let late = iso("2026-12-08T23:58:00+01:00")
        #expect(HealthRules.isRefreshDue(lastRead: late, now: late.addingTimeInterval(180), time: time, force: false))
        // Horloge revenue en arrière.
        #expect(HealthRules.isRefreshDue(lastRead: read, now: read.addingTimeInterval(-60), time: time, force: false))
    }

    @Test func formats() {
        #expect(HealthFormat.steps(8431.6) == "8\u{202F}432\u{00A0}pas")
        #expect(HealthFormat.kcal(1849.5) == "1\u{202F}850\u{00A0}kcal")
    }
}

struct HealthPolicyTests {
    func visibility(_ change: (inout HealthVisibility) -> Void = { _ in }) -> HealthVisibility {
        var value = HealthVisibility(isAppActive: true, isPageShown: true, hasCoveringScreen: false, isBlackout: false,
                                     isGoodNight: false, isAbsent: false, isGuest: false)
        change(&value)
        return value
    }

    @Test func hiddenInGuestMode() {
        #expect(HealthPolicy.isShown(isGuest: false))
        #expect(!HealthPolicy.isShown(isGuest: true))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.isGuest = true }))
    }

    @Test func readsOnlyWhenLookedAt() {
        #expect(HealthPolicy.shouldRefresh(visibility()))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.isAppActive = false }))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.isPageShown = false }))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.hasCoveringScreen = true }))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.isBlackout = true }))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.isGoodNight = true }))
        #expect(!HealthPolicy.shouldRefresh(visibility { $0.isAbsent = true }))
    }
}

@MainActor
struct HealthServiceTests {
    func service(_ provider: FakeHealthProvider, clock: TestClock) -> HealthDataService {
        HealthDataService(mode: .live, provider: provider, clock: clock, time: .paris)
    }

    @Test func aggregatesDayAndWeekInParisTime() async throws {
        let provider = FakeHealthProvider([
            (.steps, "2026-12-06T23:55:00+01:00", 400),   // dimanche précédent : hors semaine
            (.steps, "2026-12-07T00:10:00+01:00", 300),   // lundi
            (.steps, "2026-12-07T18:00:00+01:00", 7000),
            (.steps, "2026-12-07T23:30:00Z", 250),        // mardi 0 h 30 à Paris
            (.steps, "2026-12-08T09:00:00+01:00", 3000),
            (.dietaryEnergy, "2026-12-07T13:00:00+01:00", 700),
            (.dietaryEnergy, "2026-12-07T20:00:00+01:00", 1100),
            (.dietaryEnergy, "2026-12-08T08:00:00+01:00", 450),
            (.activeEnergy, "2026-12-08T09:00:00+01:00", 180),
            (.steps, "2026-12-09T00:00:00+01:00", 999),   // demain
        ])
        let clock = TestClock(iso("2026-12-08T12:00:00+01:00"))
        let health = service(provider, clock: clock)
        await health.refresh(force: false)
        let summary = try #require(health.summary)
        #expect(health.status == .loaded)
        #expect(summary.days.count == 2)
        #expect(summary.days[0].steps == 7300)
        #expect(summary.days[0].consumedKcal == 1800)
        #expect(summary.days[0].activeKcal == nil)
        #expect(summary.today(now: clock.now, time: .paris)?.steps == 3250)
        #expect(summary.today(now: clock.now, time: .paris)?.consumedKcal == 450)
        #expect(summary.today(now: clock.now, time: .paris)?.activeKcal == 180)
        #expect(summary.weekTotal(.steps) == 10_550)
        #expect(summary.weekAverage(.steps) == 7300)
        #expect(provider.authorizationCount == 1)
    }

    @Test func readsAreSpacedOut() async {
        let provider = FakeHealthProvider()
        let clock = TestClock(iso("2026-12-08T12:00:00+01:00"))
        let health = service(provider, clock: clock)
        await health.refresh(force: false)
        let first = provider.callCount
        // Une lecture par mesure pour toute la semaine (mardi : deux jours), pas une par jour.
        #expect(first == HealthMetric.allCases.count)
        clock.advance(by: 300)
        await health.refresh(force: false)
        #expect(provider.callCount == first)
        clock.advance(by: 300)
        provider.add(.steps, "2026-12-08T12:05:00+01:00", 42)
        await health.refresh(force: false)
        #expect(provider.callCount == 2 * first)
        #expect(health.summary?.today(now: clock.now, time: .paris)?.steps == 42)
        #expect(provider.authorizationCount == 1)
    }

    @Test func failureKeepsTheLastSummary() async {
        let provider = FakeHealthProvider([(.steps, "2026-12-08T09:00:00+01:00", 3000)])
        let clock = TestClock(iso("2026-12-08T12:00:00+01:00"))
        let health = service(provider, clock: clock)
        await health.refresh(force: false)
        provider.failure = URLError(.unknown)
        await health.refresh(force: true)
        #expect(health.status == .stale("Lecture de Santé impossible."))
        #expect(health.summary?.today(now: clock.now, time: .paris)?.steps == 3000)
        #expect(health.health == .degraded("Lecture de Santé impossible."))
    }

    @Test func unavailableDevice() async {
        let provider = FakeHealthProvider()
        provider.available = false
        let health = service(provider, clock: TestClock(iso("2026-12-08T12:00:00+01:00")))
        await health.refresh(force: false)
        #expect(health.summary == nil)
        #expect(health.health == .unavailable("Santé n'est pas disponible sur cet appareil."))
        #expect(provider.callCount == 0)
    }

    @Test func demoFillsTheWeekAndTodayGrowsWithTheHour() async throws {
        let clock = TestClock(iso("2026-12-10T07:30:00+01:00"))
        let provider = DemoHealthProvider(clock: clock, time: .paris)
        let health = HealthDataService(mode: .demo, provider: provider, clock: clock, time: .paris)
        await health.refresh(force: false)
        let morning = try #require(health.summary)
        #expect(morning.days.count == 4)
        #expect(morning.days[0].steps == 7420)
        #expect(morning.today(now: clock.now, time: .paris)?.consumedKcal == nil)
        clock.set(iso("2026-12-10T21:00:00+01:00"))
        await health.refresh(force: false)
        #expect(health.summary?.today(now: clock.now, time: .paris)?.consumedKcal == 1980)
        #expect((health.summary?.today(now: clock.now, time: .paris)?.steps ?? 0) > (morning.today(now: clock.now, time: .paris)?.steps ?? 0))
    }

    @Test func liveIsNotDeliveredAndGuestHidesTheCard() async throws {
        #expect(!HealthServiceFactory.isLiveAvailable)
        let services = AppServices(environment: .preview())
        await services.setMode(.live, for: .health)
        #expect(services.effectiveMode(for: .health) == .demo)
        #expect(services.health.mode == .demo)
        #expect(HealthPolicy.isShown(isGuest: services.modes.isActive(.guest)))
        try services.environment.secrets.set("1234", for: .guestExitCode)
        try await services.house.activateMode(.guest)
        #expect(!HealthPolicy.isShown(isGuest: services.modes.isActive(.guest)))
    }
}
