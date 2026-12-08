import Foundation

/// Vie administrative : abonnements, échéances et épargne saisis sur l'iPad (fichier `admin-data`),
/// et rappels d'échéance envoyés une seule fois sur l'iPhone.
@MainActor
@Observable
final class AdminController {
    static let dataKey = "admin-data"
    static let ledgerKey = "admin-reminders"
    /// Les rappels se jouent au jour près : un coup d'œil tous les quarts d'heure suffit, sans réseau.
    static let checkInterval: Duration = .seconds(900)

    private(set) var data: AdminData
    private(set) var saveError: String?

    @ObservationIgnored private var ledger: DeadlineReminderLedger
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isChecking = false
    @ObservationIgnored private var blocksWrites = false
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let time: TimeContext
    @ObservationIgnored private let notifier: @MainActor () -> any NotifierService
    @ObservationIgnored private let isQuiet: @MainActor () -> Bool

    convenience init(services: AppServices) {
        let environment = services.environment
        self.init(store: environment.store, clock: environment.clock, time: environment.time,
                  seedsDemo: environment.defaultMode == .demo,
                  notifier: { [unowned services] in services.notifier },
                  isQuiet: { [unowned services] in services.modes.isActive(.goodNight) })
    }

    /// - Parameter seedsDemo: sans fichier enregistré, montre des exemples (simulateur) ; ils ne sont écrits
    ///   qu'à la première modification.
    init(store: any LocalStore, clock: any AppClock, time: TimeContext, seedsDemo: Bool,
         notifier: @escaping @MainActor () -> any NotifierService, isQuiet: @escaping @MainActor () -> Bool = { false }) {
        self.store = store
        self.clock = clock
        self.time = time
        self.notifier = notifier
        self.isQuiet = isQuiet
        if let saved = store.load(AdminData.self, key: Self.dataKey) {
            data = saved
        } else {
            if store.contains(key: Self.dataKey) {
                blocksWrites = !Self.setAside(store: store, now: clock.now, time: time)
            }
            data = seedsDemo ? AdminDemoData.make(now: clock.now, time: time) : AdminData()
        }
        ledger = store.load(DeadlineReminderLedger.self, key: Self.ledgerKey) ?? DeadlineReminderLedger()
    }

    /// Clé du fichier mis de côté : `admin-data.unreadable-20261208-103000` (fichier `.json`).
    static func unreadableKey(now: Date, time: TimeContext) -> String {
        let parts = time.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let stamp = String(format: "%04d%02d%02d-%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                           parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        return "\(dataKey).unreadable-\(stamp)"
    }

    /// Un fichier illisible est renommé avant toute écriture : la saisie d'Erki reste récupérable à la main.
    /// S'il ne peut pas être déplacé, rien n'est écrit par-dessus pendant cette session.
    private static func setAside(store: any LocalStore, now: Date, time: TimeContext) -> Bool {
        let key = unreadableKey(now: now, time: time)
        do {
            try store.move(key: dataKey, to: key)
            Log.storage.error("Vie administrative illisible, fichier mis de côté : \(key, privacy: .public)")
            return true
        } catch {
            Log.storage.error("Vie administrative illisible et non déplacée : \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func start() {
        guard loop == nil else { return }
        let clock = clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkReminders()
                do { try await clock.sleep(for: Self.checkInterval) } catch { return }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    // MARK: Rappels

    /// Envoie les rappels dus. Un rappel n'est marqué fait qu'une fois parti : après un échec (réseau,
    /// iPhone pas encore appairé), il repart au passage suivant tant que sa fenêtre est ouverte.
    func checkReminders() async {
        guard !isChecking, !isQuiet() else { return }
        isChecking = true
        defer { isChecking = false }
        let now = clock.now
        let pending = DeadlineRules.dueReminders(data.deadlines, now: now, ledger: ledger, time: time)
        guard !pending.isEmpty else { return }
        let format = FrenchFormat(time: time)
        for reminder in pending {
            do {
                try await notifier().send(DeadlineRules.message(reminder, format: format))
                DeadlineRules.markSent(reminder, in: &ledger, now: now)
                saveLedger()
                Log.admin.info("Rappel d'échéance envoyé (\(reminder.kind.rawValue, privacy: .public), J-\(reminder.due.daysLeft))")
            } catch {
                Log.admin.error("Rappel d'échéance non envoyé : \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: Modifications

    func save(_ subscription: Subscription) {
        upsert(subscription, in: \.subscriptions)
    }

    func save(_ deadline: AdminDeadline) {
        upsert(deadline, in: \.deadlines)
        Task { await checkReminders() }
    }

    func save(_ goal: SavingsGoal) {
        upsert(goal, in: \.goals)
    }

    func deleteSubscription(_ id: Subscription.ID) {
        data.subscriptions.removeAll { $0.id == id }
        persist()
    }

    func deleteDeadline(_ id: AdminDeadline.ID) {
        data.deadlines.removeAll { $0.id == id }
        persist()
    }

    func deleteGoal(_ id: SavingsGoal.ID) {
        data.goals.removeAll { $0.id == id }
        persist()
    }

    private func upsert<Item: Identifiable>(_ item: Item, in path: WritableKeyPath<AdminData, [Item]>) {
        if let index = data[keyPath: path].firstIndex(where: { $0.id == item.id }) {
            data[keyPath: path][index] = item
        } else {
            data[keyPath: path].append(item)
        }
        persist()
    }

    private func persist() {
        guard !blocksWrites else {
            saveError = "Fichier existant illisible : modification non enregistrée pour ne pas l'écraser."
            return
        }
        do {
            try store.save(data, key: Self.dataKey)
            saveError = nil
        } catch {
            saveError = "Modification non enregistrée sur l'iPad."
            Log.storage.error("Vie administrative non enregistrée : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func saveLedger() {
        do {
            try store.save(ledger, key: Self.ledgerKey)
        } catch {
            Log.storage.error("Rappels d'échéance non enregistrés : \(error.localizedDescription, privacy: .public)")
        }
    }
}
