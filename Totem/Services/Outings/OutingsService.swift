import Foundation

/// Sorties du week-end à Toulouse.
@MainActor
protocol OutingsService: TotemService {
    /// Événements du week-end en cache, séances réduites au week-end.
    var events: [OutingEvent] { get }
    /// Week-end auquel `events` se rapporte.
    var window: WeekendWindow? { get }
    var status: FetchStatus { get }
    /// Dernière lecture réussie de `events`.
    var updatedAt: Date? { get }

    /// Relit l'agenda si le cache date d'un autre jour ou d'un autre week-end ; sinon ne fait rien.
    func refreshIfNeeded() async
}

/// Démo : un week-end toulousain plausible, recalé sur le week-end qui vient.
@MainActor
@Observable
final class DemoOutingsService: OutingsService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let status = FetchStatus.loaded
    private(set) var events: [OutingEvent] = []
    private(set) var window: WeekendWindow?
    private(set) var updatedAt: Date?
    private let clock: any AppClock
    private let time: TimeContext

    init(clock: any AppClock, time: TimeContext) {
        self.clock = clock
        self.time = time
        build()
    }

    func refreshIfNeeded() async {
        guard window?.key != OutingRules.window(now: clock.now, time: time).key else { return }
        build()
    }

    private func build() {
        updatedAt = clock.now
        let window = OutingRules.window(now: clock.now, time: time)
        self.window = window
        events = Self.make(window: window, time: time)
    }

    nonisolated static func make(window: WeekendWindow, time: TimeContext) -> [OutingEvent] {
        let friday = time.startOfDay(window.start)
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0, hours: Double = 2) -> OutingSession {
            let start = time.date(on: time.startOfDay(friday, offsetDays: dayOffset), at: WallClock(hour: hour, minute: minute))
            return OutingSession(start: start, end: start.addingTimeInterval(hours * 3600))
        }
        let longRun = (0..<3).map { at($0, 10, hours: 8) }
        return [
            OutingEvent(id: "demo-1", title: "Orchestre national du Capitole : Brahms et Dvořák",
                        place: "Halle aux Grains", city: "Toulouse", conditions: "De 12 € à 45 €",
                        keywords: ["concert", "classique"], sessions: [at(0, 20)], agenda: "Halle aux Grains"),
            OutingEvent(id: "demo-2", title: "Concert de Noël du Conservatoire", place: "Auditorium Saint-Pierre-des-Cuisines",
                        city: "Toulouse", conditions: "Entrée gratuite sur réservation", keywords: ["chorale"],
                        sessions: [at(2, 17)], agenda: "Conservatoire de Toulouse"),
            OutingEvent(id: "demo-3", title: "Le Misanthrope", place: "Théâtre de la Cité", city: "Toulouse",
                        conditions: "Plein tarif 26 €, réduit 12 €", keywords: ["théâtre"],
                        sessions: [at(0, 20, 30), at(1, 20, 30)], agenda: "Théâtre de la Cité"),
            OutingEvent(id: "demo-4", title: "Ciné-concert : Nosferatu", place: "Cinémathèque de Toulouse", city: "Toulouse",
                        conditions: "8 €", keywords: ["cinéma", "muet"], sessions: [at(1, 21)], agenda: "Cinémathèque de Toulouse"),
            OutingEvent(id: "demo-5", title: "Visite guidée : les hôtels particuliers du quartier Saint-Étienne",
                        place: "Office de tourisme, square Charles-de-Gaulle", city: "Toulouse", conditions: "Gratuit, sur inscription",
                        keywords: ["visite", "patrimoine"], sessions: [at(1, 14, 30, hours: 1.5)], agenda: "Monuments de Toulouse"),
            OutingEvent(id: "demo-6", title: "Exposition : Toulouse, 200 ans de photographie", place: "Les Abattoirs",
                        city: "Toulouse", conditions: "Entrée libre", keywords: ["exposition", "photographie"],
                        sessions: longRun, sessionCount: 90, firstStart: time.startOfDay(friday, offsetDays: -40),
                        lastEnd: time.startOfDay(friday, offsetDays: 60), agenda: "Les Abattoirs"),
            OutingEvent(id: "demo-7", title: "Marché de Noël des créateurs", place: "Place du Capitole", city: "Toulouse",
                        conditions: "Accès libre", keywords: ["marché", "Noël"], sessions: longRun, sessionCount: 30,
                        firstStart: time.startOfDay(friday, offsetDays: -14), lastEnd: time.startOfDay(friday, offsetDays: 16)),
            OutingEvent(id: "demo-8", title: "Atelier parents-enfants : lanternes de papier", place: "Quai des Savoirs",
                        city: "Toulouse", conditions: "5 €", keywords: ["atelier", "famille"], sessions: [at(2, 10, 30)],
                        ageMin: 5, ageMax: 12),
            OutingEvent(id: "demo-9", title: "Psykup", place: "Le Bikini", city: "Toulouse", conditions: "À partir de 25.5 €",
                        keywords: ["metal"], sessions: [at(1, 20)], agenda: "Le Bikini"),
        ]
    }
}

/// OpenAgenda via Opendatasoft, sans clé : une lecture par jour au plus, quand la carte est regardée.
@MainActor
@Observable
final class LiveOutingsService: OutingsService {
    static let cacheKey = "outings-cache"

    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok
    private(set) var status: FetchStatus
    private(set) var events: [OutingEvent]
    private(set) var window: WeekendWindow?

    @ObservationIgnored private var cache: OutingCache

    var updatedAt: Date? {
        guard let window, cache.windowKey == window.key else { return nil }
        return cache.fetchedAt
    }
    @ObservationIgnored private var isFetching = false
    private let transport: any HTTPTransport
    private let clock: any AppClock
    private let time: TimeContext
    private let store: any LocalStore

    init(transport: any HTTPTransport, clock: any AppClock, time: TimeContext, store: any LocalStore) {
        self.transport = transport
        self.clock = clock
        self.time = time
        self.store = store
        let cache = store.load(OutingCache.self, key: Self.cacheKey) ?? OutingCache()
        self.cache = cache
        let current = OutingRules.window(now: clock.now, time: time)
        if cache.windowKey == current.key, cache.fetchedAt != nil {
            events = cache.events
            window = current
            status = .loaded
        } else {
            events = []
            status = .idle
        }
    }

    func refreshIfNeeded() async {
        let now = clock.now
        let target = OutingRules.window(now: now, time: time)
        if window?.key != target.key {
            // Nouveau week-end : l'ancien ne doit plus s'afficher, même si la lecture échoue.
            let cached = cache.windowKey == target.key && cache.fetchedAt != nil
            events = cached ? cache.events : []
            window = cached ? target : nil
            status = cached ? .loaded : .idle
        }
        guard !isFetching, OutingRules.shouldFetch(cache: cache, window: target, now: now, time: time) else { return }
        isFetching = true
        defer { isFetching = false }
        cache.lastAttempt = now
        save()
        let hasData = window?.key == target.key && cache.fetchedAt != nil
        if !hasData { status = .loading }
        do {
            let (data, response) = try await transport.data(for: OutingAPI.request(window: target))
            guard (200..<300).contains(response.statusCode) else { throw HTTPError.status(response.statusCode, nil) }
            let parsed = OutingRules.trimmed(try OutingRules.parse(data), to: target)
            cache.windowKey = target.key
            cache.events = parsed
            cache.fetchedAt = clock.now
            save()
            events = parsed
            window = target
            status = .loaded
            health = .ok
            Log.reports.info("Sorties reçues : \(parsed.count) événements pour le week-end du \(target.key, privacy: .public)")
        } catch {
            let message = (error as? HTTPError)?.errorDescription ?? "Agenda des sorties illisible."
            status = hasData ? .stale(message) : .failed(message)
            health = .degraded(message)
            Log.reports.error("Sorties indisponibles : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        do {
            try store.save(cache, key: Self.cacheKey)
        } catch {
            Log.storage.error("Cache des sorties non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}

@MainActor
enum OutingsServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment) -> any OutingsService {
        switch mode {
        case .demo:
            DemoOutingsService(clock: environment.clock, time: environment.time)
        case .live:
            LiveOutingsService(transport: environment.http, clock: environment.clock, time: environment.time,
                               store: environment.store)
        }
    }
}
