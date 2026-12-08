import Foundation

/// Journal de la maison et rapports de la semaine et du mois : relevé à la minute sans réseau, notification
/// iPhone une seule fois le lundi et le 1er du mois, dépôt facultatif dans Supabase pour Claude.
@MainActor
@Observable
final class ReportsController {
    static let logKey = "house-log"
    static let ledgerKey = "report-ledger"
    static let tickInterval: Duration = .seconds(60)
    /// Les durées s'accumulent en mémoire et partent sur le disque par paquets : la mémoire flash n'a pas
    /// à suivre chaque minute.
    static let saveInterval: TimeInterval = 15 * 60

    private(set) var log: HouseLog

    @ObservationIgnored private var ledger: ReportLedger
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isDelivering = false
    @ObservationIgnored private var lastSave: Date?
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored let time: TimeContext
    @ObservationIgnored private let observe: @MainActor () -> HouseObservation
    @ObservationIgnored private let notifier: @MainActor () -> any NotifierService
    @ObservationIgnored private let reportsService: @MainActor () -> (any ReportsSupabaseService)?
    @ObservationIgnored private let isQuiet: @MainActor () -> Bool

    convenience init(services: AppServices) {
        let environment = services.environment
        self.init(store: environment.store, clock: environment.clock, time: environment.time,
                  seedsDemo: environment.defaultMode == .demo,
                  observe: { [unowned services] in HouseObservation.current(services) },
                  notifier: { [unowned services] in services.notifier },
                  reportsService: { [unowned services] in services.supabase.reports },
                  isQuiet: { [unowned services] in services.modes.isActive(.goodNight) })
    }

    /// - Parameter seedsDemo: sans journal enregistré, part de dix semaines d'exemple (simulateur).
    init(store: any LocalStore, clock: any AppClock, time: TimeContext, seedsDemo: Bool,
         observe: @escaping @MainActor () -> HouseObservation,
         notifier: @escaping @MainActor () -> any NotifierService,
         reportsService: @escaping @MainActor () -> (any ReportsSupabaseService)? = { nil },
         isQuiet: @escaping @MainActor () -> Bool = { false }) {
        self.store = store
        self.clock = clock
        self.time = time
        self.observe = observe
        self.notifier = notifier
        self.reportsService = reportsService
        self.isQuiet = isQuiet
        if let saved = store.load(HouseLog.self, key: Self.logKey) {
            log = saved
        } else {
            log = seedsDemo ? ReportDemoData.make(now: clock.now, time: time) : HouseLog()
        }
        ledger = store.load(ReportLedger.self, key: Self.ledgerKey) ?? ReportLedger()
    }

    func start() {
        guard loop == nil else { return }
        let clock = clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                await self?.deliver()
                do { try await clock.sleep(for: Self.tickInterval) } catch { return }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        save()
    }

    func report(_ kind: ReportKind, now: Date) -> HouseReport {
        ReportRules.lastReport(kind, log: log, now: now, time: time)
    }

    // MARK: Relevé

    func sample() {
        let now = clock.now
        let previousDay = log.memory.lastSampleAt.map { HouseLogRules.dayKey($0, time: time) }
        let counted = HouseLogRules.record(observe(), at: now, into: &log, time: time)
        let dayChanged = previousDay != HouseLogRules.dayKey(now, time: time)
        if counted || dayChanged || lastSave.map({ now.timeIntervalSince($0) >= Self.saveInterval }) ?? true {
            save()
        }
    }

    // MARK: Notifications et dépôt

    /// Notification iPhone et dépôt pour Claude. Chacun n'est marqué fait qu'une fois réussi : après un échec,
    /// il repart au passage suivant tant que sa fenêtre est ouverte.
    func deliver() async {
        guard !isDelivering else { return }
        isDelivering = true
        defer { isDelivering = false }
        let now = clock.now
        if !isQuiet() {
            for report in ReportDeliveryRules.dueNotifications(log: log, ledger: ledger, now: now, time: time) {
                do {
                    try await notifier().send(ReportDeliveryRules.message(report, time: time))
                    ledger.markNotified(report.period.key)
                    saveLedger()
                    Log.reports.info("Rapport envoyé à l'iPhone : \(report.period.key, privacy: .public)")
                } catch {
                    Log.reports.error("Rapport non envoyé : \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        guard let service = reportsService(), service.canDeposit else { return }
        for report in ReportDeliveryRules.dueDeposits(log: log, ledger: ledger, now: now, time: time) {
            do {
                try await service.deposit(ReportDeposit(report, time: time))
                ledger.markDeposited(report.period.key)
                saveLedger()
                Log.reports.info("Rapport déposé pour Claude : \(report.period.key, privacy: .public)")
            } catch {
                Log.reports.error("Rapport non déposé : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: Disque

    private func save() {
        do {
            try store.save(log, key: Self.logKey)
            lastSave = clock.now
        } catch {
            Log.storage.error("Journal de la maison non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveLedger() {
        do {
            try store.save(ledger, key: Self.ledgerKey)
        } catch {
            Log.storage.error("Suivi des rapports non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension HouseObservation {
    /// Lecture des services : présence, lampes, modes, cuisine, minuteurs, sites et énergie.
    @MainActor
    static func current(_ services: AppServices) -> HouseObservation {
        var observation = HouseObservation()
        observation.presence = services.supabase.presence.state
        let hue = services.hue
        if hue.connection == .connected {
            observation.lightsOn = ArrivalDepartureRules.forgottenLights(hue.lights, chargerId: hue.chargerPlugId).count
        }
        observation.isGoodNight = services.modes.isActive(.goodNight)
        observation.isFireplace = services.ambiance.fireplace.isActive
        if case .cooking(let id) = services.router.screen,
           let recipe = services.supabase.recipes.recipes.first(where: { $0.id == id }) {
            observation.cooking = Cooking(recipeId: id, title: recipe.title)
        }
        observation.finishedTimers = services.kitchenTimers.history
            .filter { $0.outcome == .finished }
            .map { FinishedTimer(id: $0.id, endedAt: $0.endedAt) }
        observation.downSiteIds = Set(services.sites.statuses.filter { $0.light == .down }.map(\.id))
        if let summary = services.energy.summary {
            // Un jour incomplet (demi-heures manquantes) fausserait les totaux : il attend d'être complet.
            observation.energyDays = [summary.reference, summary.day].compactMap { day in
                guard let day, !day.hasCurve || day.missingSlots == 0 else { return nil }
                return EnergyDayTotal(day: day.date, kWh: day.totalKWh)
            }
        }
        return observation
    }
}

/// Dix semaines d'exemple pour le simulateur, stables d'un lancement à l'autre.
enum ReportDemoData {
    static func make(now: Date, time: TimeContext) -> HouseLog {
        var log = HouseLog()
        let recipes = ["Gratin dauphinois", "Riz sauté aux légumes", "Soupe de potiron", "Lasagnes", "Curry de lentilles"]
        for offset in 1...70 {
            let date = time.startOfDay(now, offsetDays: -offset)
            let weekday = time.weekday(of: date)
            let seed = offset * 7 + 3
            var day = HouseLogDay()
            // Hiver : un peu plus chaque semaine qu'on remonte vers l'automne en moins.
            day.energyKWh = (weekday.isWeekend ? 14.5 : 11.2) + Double(seed % 5) * 0.6 - Double(offset) * 0.03
            let away = weekday.isWeekend ? 3.0 + Double(seed % 4) : 9.5 + Double(seed % 3)
            day.absentSeconds = away * 3600
            day.presentSeconds = (24 - away) * 3600
            if seed % 9 == 0 { day.lightsAwaySeconds = Double(20 + seed % 50) * 60 }
            if weekday.isWeekend || seed % 4 == 0 { day.recipes = [recipes[seed % recipes.count]] }
            day.timers = day.recipes.isEmpty ? (seed % 3 == 0 ? 1 : 0) : 1 + seed % 3
            day.goodNights = seed % 5 == 0 ? 0 : 1
            day.fireplaceSessions = weekday == .saturday || (weekday == .friday && seed % 2 == 0) ? 1 : 0
            if offset == 12 {
                day.siteIncidents = 1
                day.siteDownSeconds = 25 * 60
            }
            log.days[HouseLogRules.dayKey(date, time: time)] = day
        }
        return log
    }
}
