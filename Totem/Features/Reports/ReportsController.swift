import Foundation
import UIKit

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
    @ObservationIgnored private var resignObserver: (any NSObjectProtocol)?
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
        // Le journal du simulateur est lui-même une démo : il peut suivre les services de démo. Sur l'iPad,
        // seuls les services réels écrivent dans le journal.
        let isDemoLog = environment.defaultMode == .demo
        self.init(store: environment.store, clock: environment.clock, time: environment.time,
                  seedsDemo: isDemoLog,
                  observe: { [unowned services] in HouseObservation.current(services, includesDemo: isDemoLog) },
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
                guard self?.tick() == true else { return }
                do { try await clock.sleep(for: Self.tickInterval) } catch { return }
            }
        }
        // L'iPad peut être tué en arrière-plan : les minutes accumulées depuis le dernier enregistrement partent
        // sur le disque avant.
        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        resignObserver = nil
        save()
    }

    /// Un passage de la boucle. Renvoie toujours vrai : appelé via une référence faible, nil signale que le
    /// contrôleur n'existe plus.
    private func tick() -> Bool {
        sample()
        deliverInBackground()
        return true
    }

    /// L'envoi peut attendre le réseau plusieurs secondes : le relevé de la minute suivante n'attend pas.
    private func deliverInBackground() {
        guard !isDelivering else { return }
        Task { [weak self] in await self?.deliver() }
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
    /// il repart 15 min plus tard, puis toutes les heures, tant que sa fenêtre est ouverte.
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
                    ledger.markFailed(ReportLedger.notifyKey(report.period.key), at: now)
                    saveLedger()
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
                ledger.markFailed(ReportLedger.depositKey(report.period.key), at: now)
                saveLedger()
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
    /// - Parameter includesDemo: faux sur l'iPad : un service resté en démo n'écrit rien dans le vrai journal.
    @MainActor
    static func current(_ services: AppServices, includesDemo: Bool) -> HouseObservation {
        func counts(_ service: any TotemService) -> Bool { includesDemo || service.mode == .live }
        var observation = HouseObservation()
        let presence = services.supabase.presence
        if counts(presence) {
            observation.presence = presence.state
        }
        let hue = services.hue
        if counts(hue), hue.connection == .connected {
            observation.lightsOn = ArrivalDepartureRules.forgottenLights(hue.lights, chargerId: hue.chargerPlugId).count
        }
        observation.isGoodNight = services.modes.isActive(.goodNight)
        observation.isFireplace = services.ambiance.fireplace.isActive
        let recipes = services.supabase.recipes
        if counts(recipes), case .cooking(let id) = services.router.screen,
           let recipe = recipes.recipes.first(where: { $0.id == id }) {
            observation.cooking = Cooking(recipeId: id, title: recipe.title)
        }
        observation.finishedTimers = services.kitchenTimers.history
            .filter { $0.outcome == .finished }
            .map { FinishedTimer(id: $0.id, endedAt: $0.endedAt) }
        if counts(services.sites) {
            observation.downSiteIds = Set(services.sites.statuses.filter { $0.light == .down }.map(\.id))
        }
        if counts(services.energy) {
            observation.energyDays = HouseLogRules.energyDays(from: services.energy.summary)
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
