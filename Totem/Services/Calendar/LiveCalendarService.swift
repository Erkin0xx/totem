import Foundation

/// Agenda de l'iPad. Logique commune au réel (EventKit) et à la démo (magasin en mémoire).
@MainActor
@Observable
class LiveCalendarService: CalendarService {
    static let refreshInterval: Duration = .seconds(300)

    let mode: ServiceMode
    private(set) var health = ServiceHealth.loading
    private(set) var authorization: CalendarAuthorization
    private(set) var events: [CalendarEvent] = []
    private(set) var calendars: [CalendarInfo] = []
    private(set) var revision = 0

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var changesTask: Task<Void, Never>?

    private let store: any EventStoreClient
    private let clock: any AppClock
    private let time: TimeContext
    private let settings: @MainActor () -> CalendarSettings

    init(store: any EventStoreClient, mode: ServiceMode = .live, clock: any AppClock, time: TimeContext,
         settings: @escaping @MainActor () -> CalendarSettings) {
        self.store = store
        self.mode = mode
        self.clock = clock
        self.time = time
        self.settings = settings
        authorization = store.authorization
    }

    func start() async {
        await refresh()
        if authorization == .notDetermined {
            // Première ouverture : la demande part seule, sans bloquer le démarrage.
            Task { await self.requestAccess() }
        }
        if changesTask == nil {
            let changes = store.changes()
            changesTask = Task { [weak self] in
                for await _ in changes {
                    guard let self else { return }
                    await self.refresh()
                }
            }
        }
        if loop == nil {
            let clock = self.clock
            // Les événements finis disparaissent et la fenêtre « demain matin » avance avec l'heure.
            loop = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await clock.sleep(for: Self.refreshInterval) } catch { return }
                    guard let self else { return }
                    await self.refresh()
                }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        changesTask?.cancel()
        changesTask = nil
    }

    func requestAccess() async {
        let granted = await store.requestFullAccess()
        Log.calendar.info("Accès complet à l'agenda : \(granted ? "accordé" : "refusé", privacy: .public)")
        await refresh()
    }

    /// Lecture élargie d'un jour en arrière : une journée entière mal bornée par sa source (fin égale au début)
    /// est rattrapée, puis la fenêtre exacte est appliquée après normalisation.
    private func storedEvents(around interval: DateInterval) -> [StoredEvent] {
        willRead(now: clock.now)
        return store.events(in: DateInterval(start: interval.start.addingTimeInterval(-86_400), end: interval.end))
    }

    /// Point d'accroche avant chaque lecture du magasin ; la démo y suit le changement de jour.
    func willRead(now: Date) {}

    func refresh() async {
        defer { revision += 1 }
        authorization = store.authorization
        guard authorization == .fullAccess else {
            events = []
            calendars = []
            health = authorization == .notDetermined
                ? .notConfigured("Autoriser l'accès à l'agenda dans Totem.")
                : .unavailable("Accès à l'agenda refusé : à autoriser dans Réglages de l'iPad, Totem, Calendriers.")
            return
        }
        calendars = store.calendars()
        let window = AgendaRules.homeInterval(now: clock.now, time: time)
        events = AgendaRules.select(storedEvents(around: window), in: window, time: time, settings: settings(),
                                    onlyVisible: true)
        health = .ok
    }

    func events(in interval: DateInterval) async -> [CalendarEvent] {
        AgendaRules.select(storedEvents(around: interval), in: interval, time: time, settings: settings())
    }

    func dayStatuses(in interval: DateInterval) async -> [DayStatus] {
        guard store.authorization == .fullAccess else { return [] }
        let totemId = (try? store.totemCalendar(create: false))?.id
        return DayStatusRules.statuses(from: storedEvents(around: interval), in: interval, totemCalendarId: totemId,
                                       partnerCalendarId: settings().partnerCalendarId, time: time)
    }

    func setStatus(_ kind: DayStatusKind, days: DateInterval) async throws {
        guard store.authorization == .fullAccess else { throw CalendarError.notAuthorized }
        let wholeDays = DayStatusRules.wholeDays(days, time: time)
        let existing = await dayStatuses(in: wholeDays)
        guard !DayStatusRules.isCovered(wholeDays, kind: kind, by: existing) else { return }
        do {
            guard let calendar = try store.totemCalendar(create: true) else {
                throw CalendarError.saveFailed("calendrier Totem introuvable")
            }
            try store.addAllDayEvent(title: kind.title, days: wholeDays, calendarId: calendar.id)
            Log.calendar.info("Statut \(kind.rawValue, privacy: .public) posé du \(self.time.iso8601(wholeDays.start), privacy: .public) au \(self.time.iso8601(wholeDays.end), privacy: .public)")
        } catch let error as CalendarError {
            throw error
        } catch {
            Log.calendar.error("Statut non enregistré : \(error.localizedDescription, privacy: .public)")
            throw CalendarError.saveFailed(error.localizedDescription)
        }
        await refresh()
    }

    /// Ne supprime que des événements du calendrier « Totem », jamais ceux d'un autre calendrier.
    func removeStatus(_ status: DayStatus) async throws {
        guard store.authorization == .fullAccess else { throw CalendarError.notAuthorized }
        guard status.isOwnedByTotem, let totem = try? store.totemCalendar(create: false) else {
            throw CalendarError.notOwnedByTotem
        }
        let targets = store.events(in: status.interval).filter {
            $0.calendarId == totem.id && AgendaRules.occurrenceId($0) == status.id
                && DayStatusRules.kind(ofTitle: $0.title) == status.kind
        }
        do {
            for event in targets {
                try store.removeEvent(identifier: event.identifier)
            }
        } catch {
            Log.calendar.error("Statut non retiré : \(error.localizedDescription, privacy: .public)")
            throw CalendarError.saveFailed(error.localizedDescription)
        }
        Log.calendar.info("Statut \(status.kind.rawValue, privacy: .public) retiré, \(targets.count) événement(s)")
        await refresh()
    }
}
