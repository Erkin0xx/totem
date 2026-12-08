import Foundation

/// Dates importantes : liste locale éditée dans les Réglages, rappel iPhone une semaine avant et
/// idée demandée à Claude par la table `commands` quand Supabase est branché.
///
/// Une vérification par minute, sans réseau sauf pour envoyer un rappel, écrire la demande à Claude
/// ou relire sa réponse (une fois par heure au plus et par demande ; le temps réel l'apporte souvent
/// avant). Un rappel est marqué envoyé et persisté dès que le notifier confirme : un redémarrage ne
/// le renvoie pas. Si l'envoi a abouti mais que la confirmation s'est perdue (réseau coupé pendant la
/// réponse), il repart au prochain essai : un doublon reste possible, un oubli non.
///
/// Demande à Claude en échec (Supabase pas encore connecté, réseau) : le rappel part sans idée, et la
/// demande est refaite au plus une fois par heure tant que Supabase n'est pas disponible et que la date
/// n'est pas passée. L'idée arrive alors seule, par sa propre notification.
@MainActor
@Observable
final class ImportantDatesCenter {
    static let datesKey = "important-dates"
    static let stateKey = "important-dates-reminders"
    static let tickInterval: Duration = .seconds(60)
    static let remoteLookupInterval: TimeInterval = 3600
    /// Notifier injoignable ou non configuré : nouvel essai au plus toutes les 30 minutes.
    static let pushRetryInterval: TimeInterval = 30 * 60
    /// Au lancement, la session Supabase n'est pas encore ouverte : sans ce délai, la demande à
    /// Claude échouerait et le rappel partirait sans idée.
    static let startupDelay: TimeInterval = 60

    enum IdeaStatus: Equatable {
        case none
        case requested
        case idea(String)
    }

    private(set) var dates: [ImportantDate]
    private(set) var state: ImportantDateReminderState

    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored let time: TimeContext
    @ObservationIgnored private let notifier: @MainActor () -> any NotifierService
    @ObservationIgnored private let commands: @MainActor () -> any CommandsService
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isChecking = false
    @ObservationIgnored private var lastPushFailure: Date?
    @ObservationIgnored private var notBefore: Date?
    @ObservationIgnored private var lastRemoteLookup: [UUID: Date] = [:]
    @ObservationIgnored private var lastRequestRetry: [String: Date] = [:]

    convenience init(services: AppServices) {
        self.init(store: services.environment.store, clock: services.environment.clock, time: services.environment.time,
                  seedDemo: services.environment.defaultMode == .demo,
                  notifier: { [unowned services] in services.notifier },
                  commands: { [unowned services] in services.supabase.commands })
    }

    init(store: any LocalStore, clock: any AppClock, time: TimeContext, seedDemo: Bool,
         notifier: @escaping @MainActor () -> any NotifierService,
         commands: @escaping @MainActor () -> any CommandsService) {
        self.store = store
        self.clock = clock
        self.time = time
        self.notifier = notifier
        self.commands = commands
        if let saved = store.load(ImportantDateList.self, key: Self.datesKey) {
            dates = saved.dates
        } else {
            dates = seedDemo ? Self.demoDates(now: clock.now, time: time) : []
        }
        state = store.load(ImportantDateReminderState.self, key: Self.stateKey) ?? ImportantDateReminderState()
    }

    private var format: FrenchFormat { FrenchFormat(time: time) }

    // MARK: Cycle de vie

    func start() {
        guard loop == nil else { return }
        let clock = clock
        notBefore = clock.now.addingTimeInterval(Self.startupDelay)
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                do { try await clock.sleep(for: Self.tickInterval) } catch { return }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    func wake() {
        Task { await check() }
    }

    // MARK: Liste

    func upcoming(now: Date, withinDays: Int? = nil) -> [UpcomingImportantDate] {
        ImportantDateRules.upcoming(dates, now: now, time: time, withinDays: withinDays)
    }

    func ideaStatus(for item: UpcomingImportantDate) -> IdeaStatus {
        guard let entry = state.entries[item.key] else { return .none }
        if let idea = entry.idea { return .idea(idea) }
        return entry.isAwaitingIdea ? .requested : .none
    }

    /// Ajoute ou remplace (même id) une date ; false si elle est invalide.
    @discardableResult
    func save(_ date: ImportantDate) -> Bool {
        guard let clean = date.validated() else { return false }
        if let index = dates.firstIndex(where: { $0.id == clean.id }) {
            dates[index] = clean
        } else {
            dates.append(clean)
        }
        persistDates()
        wake()
        return true
    }

    func remove(_ id: ImportantDate.ID) {
        dates.removeAll { $0.id == id }
        persistDates()
    }

    // MARK: Rappels

    /// Une passe : rappels dus, demandes à Claude, réponses reçues. Public pour les tests.
    func check() async {
        let now = clock.now
        guard !isChecking, now >= notBefore ?? .distantPast else { return }
        isChecking = true
        defer { isChecking = false }
        let before = state
        state.prune(now: now)
        if ImportantDateRules.canNotify(at: now, time: time) {
            await sendReminders(now: now)
        }
        await retryRequests(now: now)
        await followIdeas(now: now)
        if state != before { persistState() }
    }

    private func sendReminders(now: Date) async {
        let due = ImportantDateRules.dueReminders(dates, now: now, time: time, notified: state.notifiedKeys)
        guard !due.isEmpty, canRetryPush(now) else { return }

        for item in due where state.entries[item.key]?.requestAttempted != true {
            var entry = state.entries[item.key] ?? .init(occurrence: item.occurrence, label: item.date.label)
            entry.requestAttempted = true
            entry.requestId = await requestIdea(for: item, now: now)
            state.entries[item.key] = entry
            persistState()
        }

        let requested = due.allSatisfy { state.entries[$0.key]?.requestId != nil }
        guard let message = ImportantDateRules.reminderMessage(due, ideaRequested: requested, format: format) else { return }
        do {
            try await notifier().send(message)
            for item in due { state.entries[item.key]?.notifiedAt = now }
            persistState()
            Log.app.info("Rappel de \(due.count) date(s) importante(s) envoyé")
        } catch {
            lastPushFailure = now
            Log.app.notice("Rappel de date importante non envoyé : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func requestIdea(for item: UpcomingImportantDate, now: Date) async -> UUID? {
        lastRequestRetry[item.key] = now
        do {
            let id = try await commands().requestFromClaude(action: ClaudeRequest.idea,
                                                            params: ImportantDateRules.ideaRequestParams(item, format: format))
            lastRemoteLookup[id] = now
            Log.app.info("Idée demandée à Claude pour une date importante")
            return id
        } catch {
            Log.app.notice("Idée non demandée à Claude : \(SupabaseServiceError.describe(error), privacy: .public)")
            return nil
        }
    }

    /// Rappel parti sans demande à Claude (échec) : nouvel essai quand Supabase est disponible.
    private func retryRequests(now: Date) async {
        let missing = state.entries.filter { _, entry in
            entry.notifiedAt != nil && entry.requestAttempted && entry.requestId == nil && !entry.requestClosed
        }
        guard !missing.isEmpty, commands().health == .ok else { return }
        for item in upcoming(now: now) where missing[item.key] != nil {
            guard now.timeIntervalSince(lastRequestRetry[item.key] ?? .distantPast) >= Self.remoteLookupInterval else { continue }
            guard let id = await requestIdea(for: item, now: now) else { continue }
            state.entries[item.key]?.requestId = id
            persistState()
        }
    }

    private func followIdeas(now: Date) async {
        let today = time.startOfDay(now)
        for key in state.entries.keys.sorted() {
            guard var entry = state.entries[key], let id = entry.requestId else { continue }
            if entry.isAwaitingIdea {
                if entry.occurrence < today {
                    // Close seulement si la base l'a bien enregistré : sinon nouvel essai dans l'heure.
                    guard now.timeIntervalSince(lastRemoteLookup[id] ?? .distantPast) >= Self.remoteLookupInterval else { continue }
                    lastRemoteLookup[id] = now
                    do {
                        try await commands().complete(id, status: .expired, result: "Date passée sans réponse.")
                        state.entries[key]?.requestClosed = true
                    } catch {
                        Log.app.notice("Demande à Claude non close : \(SupabaseServiceError.describe(error), privacy: .public)")
                    }
                    continue
                }
                var command = commands().recentCommands.first { $0.id == id }
                if command?.status ?? .pending == .pending,
                   now.timeIntervalSince(lastRemoteLookup[id] ?? .distantPast) >= Self.remoteLookupInterval {
                    lastRemoteLookup[id] = now
                    command = await commands().fetchCommand(id) ?? command
                }
                switch ImportantDateRules.ideaOutcome(command) {
                case .waiting: continue
                case .closed: entry.requestClosed = true
                case .idea(let text): entry.idea = text
                }
                state.entries[key] = entry
            }
            if let idea = entry.idea, !entry.ideaNotified, entry.occurrence >= today,
               ImportantDateRules.canNotify(at: now, time: time), canRetryPush(now) {
                do {
                    try await notifier().send(ImportantDateRules.ideaMessage(label: entry.label, idea: idea))
                    state.entries[key]?.ideaNotified = true
                } catch {
                    lastPushFailure = now
                    Log.app.notice("Idée de Claude non envoyée : \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private func canRetryPush(_ now: Date) -> Bool {
        guard let lastPushFailure else { return true }
        return now.timeIntervalSince(lastPushFailure) >= Self.pushRetryInterval || now < lastPushFailure
    }

    // MARK: Stockage

    private func persistDates() {
        do {
            try store.save(ImportantDateList(dates: dates), key: Self.datesKey)
        } catch {
            Log.storage.error("Dates importantes non enregistrées : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persistState() {
        do {
            try store.save(state, key: Self.stateKey)
        } catch {
            Log.storage.error("État des rappels non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Démo

    /// Dates de démonstration, placées par rapport à aujourd'hui pour que le rappel de l'accueil se voie.
    /// Ids fixes : un relancement ne renvoie pas le rappel déjà parti.
    static func demoDates(now: Date, time: TimeContext) -> [ImportantDate] {
        func shifted(_ days: Int, _ id: Int, label: String, yearsAgo: Int, yearly: Bool, person: String?) -> ImportantDate {
            let day = time.startOfDay(now, offsetDays: days)
            let parts = time.calendar.dateComponents([.year, .month, .day], from: day)
            let uuid = UUID(uuidString: "0D47E000-0000-4000-8000-00000000000\(id)")!
            return ImportantDate(id: uuid, label: label, year: (parts.year ?? 2026) - yearsAgo, month: parts.month ?? 1,
                                 day: parts.day ?? 1, isYearly: yearly, person: person)
        }
        return [
            shifted(5, 1, label: "Anniversaire de rencontre", yearsAgo: 3, yearly: true, person: "Léa"),
            shifted(23, 2, label: "Anniversaire de Léa", yearsAgo: 30, yearly: true, person: "Léa"),
            shifted(52, 3, label: "Mariage de Julie et Hugo", yearsAgo: 0, yearly: false, person: nil),
        ]
    }
}
