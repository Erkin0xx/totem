import Foundation

/// Calendrier scolaire de la zone choisie (vacances, ponts).
@MainActor
protocol SchoolHolidayService: TotemService {
    /// Périodes connues, toutes zones lues confondues ; filtrer par zone avant d'afficher.
    var holidays: [SchoolHoliday] { get }
    var status: FetchStatus { get }

    /// Relit l'open data si le cache a plus d'une semaine ou si la zone a changé ; sinon ne fait rien.
    func refreshIfNeeded(zone: String) async
}

/// Démo : dates réelles de la zone C (2026 à 2028), reprises pour la zone demandée.
@MainActor
@Observable
final class DemoSchoolHolidayService: SchoolHolidayService {
    let mode = ServiceMode.demo
    let health = ServiceHealth.ok
    let status = FetchStatus.loaded
    private(set) var holidays: [SchoolHoliday]
    private let time: TimeContext

    init(time: TimeContext, zone: String) {
        self.time = time
        holidays = Self.make(zone: zone, time: time)
    }

    func refreshIfNeeded(zone: String) async {
        guard !holidays.contains(where: { $0.zone == zone }) else { return }
        holidays = Self.make(zone: zone, time: time)
    }

    nonisolated static func make(zone: String, time: TimeContext) -> [SchoolHoliday] {
        func day(_ text: String) -> Date {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            return time.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) ?? Date()
        }
        // Deux derniers champs : début seul publié, fin publiée égale au début.
        let periods: [(String, String, String, Bool, Bool)] = [
            ("Vacances de la Toussaint", "2026-10-17", "2026-11-02", false, false),
            ("Vacances de Noël", "2026-12-19", "2027-01-04", false, false),
            ("Vacances d'hiver", "2027-02-06", "2027-02-22", false, false),
            ("Vacances de printemps", "2027-04-03", "2027-04-19", false, false),
            ("Pont de l'Ascension", "2027-05-07", "2027-05-08", false, true),
            ("Vacances d'été", "2027-07-03", "2027-09-02", false, false),
            ("Vacances de la Toussaint", "2027-10-23", "2027-11-08", false, false),
            ("Vacances de Noël", "2027-12-18", "2028-01-03", false, false),
            ("Vacances d'hiver", "2028-02-12", "2028-02-28", false, false),
            ("Vacances de printemps", "2028-04-15", "2028-05-02", false, false),
            ("Pont de l'Ascension", "2028-05-25", "2028-05-29", false, false),
            ("Vacances d'été", "2028-07-04", "2028-07-05", true, true),
        ]
        return periods.map { name, start, end, startOnly, synthetic in
            SchoolHoliday(name: name, zone: zone, start: day(start), end: day(end), isStartOnly: startOnly,
                          hasSyntheticEnd: synthetic)
        }
    }
}

/// data.education.gouv.fr, sans clé, mis en cache sur le disque et relu une fois par semaine au plus.
@MainActor
@Observable
final class LiveSchoolHolidayService: SchoolHolidayService {
    static let cacheKey = "school-holidays-cache"

    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok
    private(set) var status: FetchStatus
    private(set) var holidays: [SchoolHoliday]

    @ObservationIgnored private var cache: SchoolHolidayCache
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
        let cache = store.load(SchoolHolidayCache.self, key: Self.cacheKey) ?? SchoolHolidayCache()
        self.cache = cache
        holidays = cache.holidays
        if cache.fetchedAt != nil {
            status = .loaded
        } else if cache.lastAttempt != nil {
            // Une tentative a échoué avant le redémarrage : pas de squelette sans fin pendant l'attente.
            status = .failed(Self.waitingMessage)
            health = .degraded(Self.waitingMessage)
        } else {
            status = .idle
        }
    }

    static let waitingMessage = "Dernière lecture échouée, nouvel essai dans quelques heures."

    func refreshIfNeeded(zone: String) async {
        let now = clock.now
        guard !isFetching, SchoolHolidayFetchPolicy.shouldFetch(cache: cache, zone: zone, now: now) else { return }
        isFetching = true
        defer { isFetching = false }
        cache.lastAttempt = now
        cache.lastAttemptZone = zone
        save()
        let hasZoneData = cache.zone == zone && !cache.holidays.isEmpty
        if !hasZoneData { status = .loading }
        do {
            let (data, response) = try await transport.data(for: SchoolHolidayAPI.request(zone: zone, now: now, time: time))
            guard (200..<300).contains(response.statusCode) else { throw HTTPError.status(response.statusCode, nil) }
            let parsed = try SchoolHolidayRules.parse(data, time: time).filter { $0.zone == zone }
            cache.zone = zone
            cache.holidays = parsed
            cache.fetchedAt = clock.now
            save()
            holidays = parsed
            status = .loaded
            health = parsed.isEmpty ? .degraded("Aucune période publiée pour \(zone).") : .ok
            Log.admin.info("Vacances scolaires reçues : \(parsed.count) périodes, \(zone, privacy: .public)")
        } catch {
            let message = (error as? HTTPError)?.errorDescription ?? "Calendrier scolaire illisible."
            status = hasZoneData ? .stale(message) : .failed(message)
            health = .degraded(message)
            Log.admin.error("Vacances scolaires indisponibles : \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        do {
            try store.save(cache, key: Self.cacheKey)
        } catch {
            Log.storage.error("Cache des vacances scolaires non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}

@MainActor
enum SchoolHolidayServiceFactory {
    static let isLiveAvailable = true

    static func make(mode: ServiceMode, environment: ServiceEnvironment, settings: SettingsStore) -> any SchoolHolidayService {
        switch mode {
        case .demo:
            DemoSchoolHolidayService(time: environment.time, zone: settings.value.admin.schoolZone)
        case .live:
            LiveSchoolHolidayService(transport: environment.http, clock: environment.clock, time: environment.time,
                                     store: environment.store)
        }
    }
}
