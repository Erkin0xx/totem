import Foundation
import os

extension Log {
    static let health = Logger(subsystem: "fr.piegelin.totem", category: "health")
}

@MainActor
protocol HealthService: TotemService {
    /// Jour et semaine en cours, tels que lus la dernière fois.
    var summary: HealthSummary? { get }
    var status: FetchStatus { get }

    /// Relit Santé si la dernière lecture date (`HealthRules.isRefreshDue`).
    func refresh(force: Bool) async
}

/// Source des totaux : HealthKit en réel, des valeurs calculées en démo, un faux dans les tests.
protocol HealthDataProvider: Sendable {
    func isAvailable() -> Bool
    func requestAuthorization() async throws
    /// Somme d'une mesure pour chaque jour, en une lecture ; nil pour un jour sans échantillon.
    func dailyTotals(_ metric: HealthMetric, days: [DateInterval]) async throws -> [Double?]
}

/// Lecture seule : pas, énergie consommée (Yazio) et énergie active, du lundi à aujourd'hui.
@MainActor
@Observable
final class HealthDataService: HealthService {
    let mode: ServiceMode
    private(set) var summary: HealthSummary?
    private(set) var status = FetchStatus.idle
    @ObservationIgnored private let provider: any HealthDataProvider
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let time: TimeContext
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private var isAuthorized = false
    @ObservationIgnored private var isReading = false

    init(mode: ServiceMode, provider: any HealthDataProvider, clock: any AppClock, time: TimeContext) {
        self.mode = mode
        self.provider = provider
        self.clock = clock
        self.time = time
    }

    var health: ServiceHealth {
        switch status {
        case .idle, .loaded: .ok
        case .loading: .loading
        case .stale(let message): .degraded(message)
        case .failed(let message): .unavailable(message)
        }
    }

    func refresh(force: Bool) async {
        let now = clock.now
        guard !isReading, HealthRules.isRefreshDue(lastRead: lastRead, now: now, time: time, force: force) else { return }
        guard provider.isAvailable() else {
            status = .failed("Santé n'est pas disponible sur cet appareil.")
            return
        }
        isReading = true
        defer { isReading = false }
        if summary == nil { status = .loading }
        do {
            if !isAuthorized {
                try await provider.requestAuthorization()
                isAuthorized = true
            }
            let days = HealthRules.weekDays(now: now, time: time)
            var totals: [HealthMetric: [Double?]] = [:]
            for metric in HealthMetric.allCases {
                totals[metric] = try await provider.dailyTotals(metric, days: days)
            }
            summary = HealthRules.summary(days: days, totals: totals, now: now)
            status = .loaded
            lastRead = now
        } catch {
            Log.health.error("Lecture de Santé en échec : \(String(describing: error), privacy: .public)")
            let message = "Lecture de Santé impossible."
            status = summary == nil ? .failed(message) : .stale(message)
            // Pas de nouvelle tentative avant l'intervalle : un refus d'accès ne se règle pas en boucle.
            lastRead = now
        }
    }
}

@MainActor
enum HealthServiceFactory {
    /// HealthKit n'est pas signable par SideStore avec le compte gratuit (décision 016) : démo seule.
    static let isLiveAvailable = false

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any HealthService {
        switch mode {
        case .live:
            HealthDataService(mode: .live, provider: HealthKitProvider(), clock: environment.clock, time: environment.time)
        case .demo:
            HealthDataService(mode: .demo, provider: DemoHealthProvider(clock: environment.clock, time: environment.time),
                              clock: environment.clock, time: environment.time)
        }
    }
}

/// Valeurs plausibles et stables par jour de semaine ; la journée en cours se remplit avec l'heure.
struct DemoHealthProvider: HealthDataProvider {
    let clock: any AppClock
    let time: TimeContext

    private static let steps: [Weekday: Double] = [
        .monday: 7420, .tuesday: 9180, .wednesday: 6230, .thursday: 10_410, .friday: 8350, .saturday: 12_120, .sunday: 5610,
    ]
    private static let consumed: [Weekday: Double] = [
        .monday: 1860, .tuesday: 2040, .wednesday: 1730, .thursday: 1980, .friday: 2250, .saturday: 2410, .sunday: 1920,
    ]
    private static let active: [Weekday: Double] = [
        .monday: 420, .tuesday: 515, .wednesday: 360, .thursday: 585, .friday: 470, .saturday: 655, .sunday: 300,
    ]

    func isAvailable() -> Bool { true }
    func requestAuthorization() async throws {}

    func dailyTotals(_ metric: HealthMetric, days: [DateInterval]) async throws -> [Double?] {
        days.map { total(metric, in: $0) }
    }

    private func total(_ metric: HealthMetric, in interval: DateInterval) -> Double? {
        let weekday = time.weekday(of: interval.start)
        let full: Double? = switch metric {
        case .steps: Self.steps[weekday]
        case .dietaryEnergy: Self.consumed[weekday]
        case .activeEnergy: Self.active[weekday]
        }
        guard let full else { return nil }
        let now = clock.now
        guard interval.contains(now) else { return now < interval.start ? nil : full }
        let minutes = Double(time.wallClock(of: now).minutesSinceMidnight)
        switch metric {
        case .steps, .activeEnergy:
            return (full * min(1, max(0, (minutes - 7 * 60) / (14 * 60)))).rounded()
        case .dietaryEnergy:
            // Repas saisis dans Yazio : petit-déjeuner, déjeuner, goûter, dîner.
            let share = minutes < 8 * 60 ? 0 : minutes < 13 * 60 ? 0.22 : minutes < 16 * 60 ? 0.58 : minutes < 20 * 60 ? 0.68 : 1
            return share == 0 ? nil : (full * share).rounded()
        }
    }
}
