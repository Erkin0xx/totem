import Foundation

struct HolidayCache: Codable, Sendable {
    /// Jours fériés par année (clé : « 2026 »).
    var years: [String: [Holiday]] = [:]
    var fetchedAt: Date?
}

/// calendrier.api.gouv.fr, mis en cache par année, avec repli sur le calcul local : les automatisations
/// (lumière du matin) ont toujours une réponse, même hors ligne.
@MainActor
@Observable
final class LiveHolidayService: HolidayService {
    static let endpoint = URL(string: "https://calendrier.api.gouv.fr/jours-feries/metropole.json")!
    static let cacheKey = "holidays-cache"
    static let maxAge: TimeInterval = 30 * 24 * 3600
    static let failureBackoff: TimeInterval = 3600

    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.ok

    @ObservationIgnored private var cache: HolidayCache
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var lastFailure: Date?

    private let transport: any HTTPTransport
    private let clock: any AppClock
    private let time: TimeContext
    private let store: any LocalStore

    init(transport: any HTTPTransport, clock: any AppClock, time: TimeContext, store: any LocalStore) {
        self.transport = transport
        self.clock = clock
        self.time = time
        self.store = store
        cache = store.load(HolidayCache.self, key: Self.cacheKey) ?? HolidayCache()
    }

    func isHoliday(_ date: Date) async -> Bool {
        let day = time.startOfDay(date)
        let year = time.calendar.component(.year, from: day)
        return await holidays(year: year).contains { $0.date == day }
    }

    func holidays(year: Int) async -> [Holiday] {
        let now = clock.now
        // Une réponse fraîche contient toutes les années que l'API connaît : une année absente l'est
        // jusqu'au prochain renouvellement, inutile de rappeler le réseau à chaque lecture.
        let isFresh = cache.fetchedAt.map { now.timeIntervalSince($0) < Self.maxAge } ?? false
        if !isFresh {
            await fetch(now: now)
        }
        if let cached = cache.years[String(year)], !cached.isEmpty {
            return cached
        }
        return HolidayRules.computed(year: year, time: time)
    }

    private func fetch(now: Date) async {
        if let fetchTask {
            await fetchTask.value
            return
        }
        if let lastFailure, now.timeIntervalSince(lastFailure) < Self.failureBackoff { return }
        let task = Task { await self.download() }
        fetchTask = task
        await task.value
        fetchTask = nil
    }

    private func download() async {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await transport.data(for: request)
            guard (200..<300).contains(response.statusCode) else {
                throw HTTPError.status(response.statusCode, nil)
            }
            let years = try HolidayRules.parseAPI(data, time: time)
            guard !years.isEmpty else { throw HTTPError.notHTTP }
            for (year, list) in years {
                cache.years[String(year)] = list
            }
            cache.fetchedAt = clock.now
            lastFailure = nil
            health = .ok
            try? store.save(cache, key: Self.cacheKey)
            Log.calendar.info("Jours fériés reçus pour \(years.count) années")
        } catch {
            lastFailure = clock.now
            health = .degraded("Jours fériés calculés localement.")
            Log.calendar.error("Jours fériés indisponibles, calcul local : \(error.localizedDescription, privacy: .public)")
        }
    }
}
