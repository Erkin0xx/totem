import CryptoKit
import Foundation

/// F1 par Jolpica (sans clé) et rugby par API-Sports (clé gratuite, 100 requêtes par jour).
/// Tout reste en cache local. Rien n'est appelé quand personne ne regarde l'accueil ou la page
/// Sport ; hors match, quelques appels par jour. Chaque appel API-Sports est compté dans le
/// stockage avant d'être fait (voir `ApiSportsBudget`).
@MainActor
@Observable
final class LiveSportService: SportService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var data: SportCache
    private(set) var f1Status = FetchStatus.idle
    private(set) var rugbyStatus = FetchStatus.idle
    private(set) var isRugbyConfigured = false
    /// Appels API-Sports du jour UTC, marge comprise dans le plafond.
    private(set) var apiSportsUsedToday = 0
    private(set) var currentDay: Date

    @ObservationIgnored private let jolpica: JolpicaClient
    @ObservationIgnored private let apiSports: ApiSportsClient
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let time: TimeContext
    @ObservationIgnored private let schedules: Bool
    @ObservationIgnored private var attention: @MainActor () -> SportAttention = { .none }
    @ObservationIgnored private var f1Error: SportFetchError?
    @ObservationIgnored private var rugbyError: SportFetchError?
    /// Passage en cours, avec l'attention pour laquelle il a été planifié.
    @ObservationIgnored private var inFlight: (task: Task<Void, Never>, attention: SportAttention, id: Int)?
    @ObservationIgnored private var passCount = 0
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isStopped = false

    nonisolated static let cacheKey = "sport-cache"
    nonisolated static let ledgerKey = "sport-apisports-requests"
    /// Réévaluation sans appel : le plan décide s'il faut appeler.
    private static let tick: Duration = .seconds(60)

    init(environment: ServiceEnvironment, schedules: Bool = true, userAgent: String = SportUserAgent.value) {
        jolpica = JolpicaClient(transport: environment.http, userAgent: userAgent)
        apiSports = ApiSportsClient(transport: environment.http)
        secrets = environment.secrets
        store = environment.store
        clock = environment.clock
        time = environment.time
        self.schedules = schedules
        data = environment.store.load(SportCache.self, key: Self.cacheKey) ?? SportCache()
        currentDay = environment.time.startOfDay(environment.clock.now)
        isRugbyConfigured = key() != nil
    }

    // MARK: Cycle de vie

    func start(attention: @escaping @MainActor () -> SportAttention) {
        self.attention = attention
        isStopped = false
        guard schedules, loop == nil else { return }
        let clock = clock
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !self.isStopped else { return }
                await self.refresh(attention: self.attention())
                do { try await clock.sleep(for: Self.tick) } catch { return }
            }
        }
    }

    func stop() {
        isStopped = true
        loop?.cancel()
        loop = nil
        inFlight?.task.cancel()
    }

    func wake() async {
        await refresh(attention: attention())
    }

    /// Un seul passage à la fois. Un appel concurrent attend le passage en cours, puis en relance un
    /// si celui-ci a été planifié pour moins (accueil alors qu'on arrive sur la page Sport).
    func refresh(attention: SportAttention) async {
        while let current = inFlight {
            await current.task.value
            if current.attention.covers(attention) { return }
            if inFlight?.id == current.id { inFlight = nil }
        }
        passCount += 1
        let id = passCount
        let task = Task { await self.perform(attention: attention) }
        inFlight = (task, attention, id)
        await task.value
        if inFlight?.id == id { inFlight = nil }
    }

    /// Arrêt demandé : plus aucun appel, même au milieu d'un passage.
    private var shouldContinue: Bool { !isStopped && !Task.isCancelled }

    private func perform(attention: SportAttention) async {
        let today = time.startOfDay(clock.now)
        if today != currentDay { currentDay = today }
        let apiKey = key()
        if isRugbyConfigured != (apiKey != nil) { isRugbyConfigured = apiKey != nil }
        if let apiKey { publishLedger(loadLedger(apiKey)) }
        // Personne ne regarde : ni appel ni changement d'état, pour ne pas redessiner pour rien.
        guard attention != .none else {
            if health == .loading { settle(apiKey: apiKey) }
            return
        }

        for (index, request) in SportFetchPlanner.f1Requests(now: clock.now, cache: data, attention: attention).enumerated() {
            // Jolpica limite à 4 requêtes par seconde sans jeton.
            if index > 0, schedules { try? await Task.sleep(for: .milliseconds(300)) }
            guard shouldContinue else { return }
            await runF1(request)
        }
        if let apiKey {
            let requests = SportFetchPlanner.rugbyRequests(
                now: clock.now, cache: data, ledger: loadLedger(apiKey), attention: attention, time: time)
            for request in requests {
                guard shouldContinue else { return }
                guard spend(apiKey) else { break }
                await runRugby(request, key: apiKey)
            }
        }
        settle(apiKey: apiKey)
    }

    // MARK: F1

    private func runF1(_ request: SportRequest) async {
        guard let path = JolpicaClient.path(for: request) else { return }
        noteAttempt(request)
        do {
            let body = try await jolpica.fetch(path: path)
            try apply(request, f1Body: body)
            f1Error = nil
        } catch _ where Task.isCancelled {
            return
        } catch let error as SportFetchError {
            f1Error = error
            Log.sport.error("Jolpica en échec \(request.key, privacy: .public) : \(error.message, privacy: .public)")
        } catch {
            f1Error = .unreadable
            Log.sport.error("Jolpica illisible \(request.key, privacy: .public)")
        }
        saveCache()
    }

    private func apply(_ request: SportRequest, f1Body body: Data) throws {
        let now = clock.now
        switch request {
        case .f1Calendar(let season):
            let calendar = try JolpicaParser.calendar(body)
            if season == "current" {
                data.calendarFetchedAt = now
                // « current » reste sur la saison finie jusqu'au changement côté Jolpica : on garde
                // le calendrier de la saison suivante déjà trouvé.
                if let existing = data.calendar, existing.season > calendar.season, !existing.races.isEmpty { break }
                if !calendar.races.isEmpty { data.calendar = calendar }
            } else {
                data.nextSeasonCheckedAt = now
                if !calendar.races.isEmpty {
                    data.calendar = calendar
                    data.calendarFetchedAt = now
                    Log.sport.info("Calendrier F1 \(calendar.season) reçu")
                }
            }
        case .f1Drivers:
            if let table = try JolpicaParser.driverStandings(body) { data.drivers = table }
            data.driversFetchedAt = now
        case .f1Constructors:
            if let table = try JolpicaParser.constructorStandings(body) { data.constructors = table }
            data.constructorsFetchedAt = now
        case .f1Results:
            if let result = try JolpicaParser.raceResult(body) { data.raceResult = result }
        case .f1Qualifying:
            if let result = try JolpicaParser.qualifying(body) { data.qualifying = result }
        default:
            break
        }
    }

    // MARK: Rugby

    private func runRugby(_ request: SportRequest, key: String) async {
        guard let route = ApiSportsClient.route(for: request) else { return }
        noteAttempt(request)
        saveCache()
        do {
            let (body, remaining) = try await apiSports.fetch(path: route.path, query: route.query, key: key)
            if let remaining { updateLedger(key) { $0.noteServerRemaining(remaining) } }
            try apply(request, rugbyBody: body)
            rugbyError = nil
        } catch _ where Task.isCancelled {
            return
        } catch let error as SportFetchError {
            fail(error, key: key, request: request)
        } catch let error as ApiSportsDecodeError {
            switch error {
            case .problem(let problem): fail(.apiSports(problem), key: key, request: request)
            case .unreadable: fail(.unreadable, key: key, request: request)
            }
        } catch {
            fail(.unreadable, key: key, request: request)
        }
        saveCache()
    }

    private func apply(_ request: SportRequest, rugbyBody body: Data) throws {
        let now = clock.now
        switch request {
        case .rugbyTeam(let team, _):
            let games = try ApiSportsParser.games(body)
            data.merge(games, now: now)
            data.teamsFetchedAt[String(team)] = now
        case .rugbyTable(let league, let season):
            if let table = try ApiSportsParser.standings(body, league: league, season: season) { data.table = table }
            data.tableFetchedAt = now
        case .rugbyGame:
            let games = try ApiSportsParser.games(body)
            data.merge(games, now: now)
            if let game = games.first {
                Log.sport.info("Score en direct \(game.id) : \(game.status.short, privacy: .public)")
            }
        default:
            break
        }
    }

    private func fail(_ error: SportFetchError, key: String, request: SportRequest) {
        rugbyError = error
        Log.sport.error("API-Sports en échec \(request.key, privacy: .public) : \(error.message, privacy: .public)")
        guard case .apiSports(let problem) = error else { return }
        if case .plan(let text) = problem {
            Log.sport.error("Offre API-Sports : \(text, privacy: .public)")
        }
        switch problem {
        case .dailyLimit:
            updateLedger(key) { $0.serverUsed = ApiSportsBudget.dailyLimit }
        case .token, .plan:
            updateLedger(key) { $0.halted = problem.message }
        case .rateLimit, .other:
            break
        }
    }

    // MARK: Test depuis les Réglages

    /// Un appel à la route `status`, compté dans le budget comme les autres.
    func testConnection() async -> SportTestOutcome {
        guard let apiKey = key() else {
            return SportTestOutcome(success: false, message: "Saisir d'abord la clé API-Sports.")
        }
        if let inFlight { await inFlight.task.value }
        guard spend(apiKey, forTest: true) else {
            return SportTestOutcome(success: false, message: "Budget API-Sports du jour épuisé (\(ApiSportsBudget.usable) appels). Réessayer après minuit UTC.")
        }
        defer { publishLedger(loadLedger(apiKey)) }
        do {
            let (body, remaining) = try await apiSports.fetch(path: "status", query: [:], key: apiKey)
            if let remaining { updateLedger(apiKey) { $0.noteServerRemaining(remaining) } }
            let account = try ApiSportsParser.account(body)
            updateLedger(apiKey) { ledger in
                ledger.serverUsed = max(ledger.serverUsed ?? 0, account.used)
                ledger.halted = nil
            }
            rugbyError = nil
            let plan = account.plan.map { " Offre \($0)." } ?? ""
            guard account.active else {
                return SportTestOutcome(success: false, message: "Clé reconnue mais abonnement inactif.\(plan)")
            }
            return SportTestOutcome(success: true, message: "Clé valide.\(plan) \(account.used) requêtes sur \(account.dailyLimit) utilisées aujourd'hui.")
        } catch let error as SportFetchError {
            if case .apiSports(let problem) = error, case .token = problem {
                updateLedger(apiKey) { $0.halted = problem.message }
            }
            return SportTestOutcome(success: false, message: error.message)
        } catch {
            return SportTestOutcome(success: false, message: "Réponse d'API-Sports illisible.")
        }
    }

    // MARK: Budget

    private func key() -> String? {
        guard let value = secrets.string(for: .apiSportsKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func fingerprint(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private func loadLedger(_ key: String) -> ApiSportsLedger {
        var ledger = store.load(ApiSportsLedger.self, key: Self.ledgerKey) ?? ApiSportsLedger()
        ledger.roll(now: clock.now, fingerprint: Self.fingerprint(key))
        return ledger
    }

    /// Compte un appel avant de le faire ; refuse si le plafond est atteint ou l'enregistrement impossible.
    private func spend(_ key: String, forTest: Bool = false) -> Bool {
        var allowed = false
        let saved = updateLedger(key) { ledger in
            guard ApiSportsBudget.remaining(ledger) > 0, forTest || ledger.halted == nil else { return }
            ledger.requests += 1
            allowed = true
        }
        return allowed && saved
    }

    @discardableResult
    private func updateLedger(_ key: String, _ change: (inout ApiSportsLedger) -> Void) -> Bool {
        var ledger = loadLedger(key)
        change(&ledger)
        do {
            try store.save(ledger, key: Self.ledgerKey)
        } catch {
            Log.sport.error("Compteur API-Sports non enregistré, appels suspendus : \(error.localizedDescription, privacy: .public)")
            return false
        }
        publishLedger(ledger)
        return true
    }

    private func publishLedger(_ ledger: ApiSportsLedger) {
        if apiSportsUsedToday != ledger.used { apiSportsUsedToday = ledger.used }
    }

    // MARK: État

    private func noteAttempt(_ request: SportRequest) {
        data.attempts[request.key] = clock.now
    }

    private func settle(apiKey: String?) {
        let newF1 = status(hasData: data.calendar != nil, error: f1Error)
        var newRugby = FetchStatus.idle
        var newHealth: ServiceHealth
        if let apiKey {
            let ledger = loadLedger(apiKey)
            if let halted = ledger.halted {
                newRugby = data.rugbyGames.isEmpty ? .failed(halted) : .stale(halted)
                // Offre insuffisante : la clé est bonne et la F1 marche, seul le rugby manque.
                newHealth = halted == ApiSportsProblem.planMessage ? .degraded(halted) : .unavailable(halted)
            } else {
                newRugby = status(hasData: !data.rugbyGames.isEmpty || !data.teamsFetchedAt.isEmpty, error: rugbyError)
                newHealth = (rugbyError ?? f1Error).map { .degraded($0.message) } ?? .ok
            }
        } else if let f1Error {
            newHealth = .degraded(f1Error.message)
        } else {
            newHealth = .notConfigured("Saisir la clé API-Sports dans Réglages, Sport, pour le rugby. La F1 fonctionne sans clé.")
        }
        if f1Status != newF1 { f1Status = newF1 }
        if rugbyStatus != newRugby { rugbyStatus = newRugby }
        if health != newHealth { health = newHealth }
    }

    private func status(hasData: Bool, error: SportFetchError?) -> FetchStatus {
        if let error { return hasData ? .stale(error.message) : .failed(error.message) }
        return hasData ? .loaded : .idle
    }

    private func saveCache() {
        do {
            try store.save(data, key: Self.cacheKey)
        } catch {
            Log.sport.error("Cache sport non enregistré : \(error.localizedDescription, privacy: .public)")
        }
    }
}
