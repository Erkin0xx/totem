import CryptoKit
import Foundation

/// Tisséo en direct. Chaque appel est compté dans le stockage avant d'être fait, sous le plafond
/// de `TransitPolicy` ; une clé refusée n'est plus utilisée tant qu'elle n'a pas changé.
@MainActor
@Observable
final class LiveTransitService: TransitService {
    let mode = ServiceMode.live
    private(set) var health = ServiceHealth.loading
    private(set) var board: TransitBoard?
    private(set) var status = FetchStatus.idle
    private(set) var requestsToday = 0

    @ObservationIgnored private let client: TisseoClient
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let store: any LocalStore
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let time: TimeContext
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var state = TransitFetchState()
    @ObservationIgnored private var fetchedStopsList: String?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    /// Actualiser touché pendant un rafraîchissement : un tour forcé de plus à la fin.
    @ObservationIgnored private var pendingForce = false

    nonisolated static let ledgerKey = "trips-requests"

    init(environment: ServiceEnvironment, settings: SettingsStore) {
        client = TisseoClient(transport: environment.http, time: environment.time)
        secrets = environment.secrets
        store = environment.store
        clock = environment.clock
        time = environment.time
        self.settings = settings
        requestsToday = loadLedger().requests
        if configurationProblem() != nil { settleNotConfigured() }
    }

    var choices: [TransitStopChoice] {
        TransitSettingsRules.usableStops(settings.value.trips.stops)
    }

    // MARK: Rafraîchissement

    func refresh(force: Bool, minimumInterval: TimeInterval?) async {
        if let inFlight {
            if force { pendingForce = true }
            await inFlight.value
            return
        }
        var force = force
        repeat {
            pendingForce = false
            let round = force
            let task = Task { await self.performRefresh(force: round, minimumInterval: minimumInterval) }
            inFlight = task
            await task.value
            inFlight = nil
            force = true
        } while pendingForce
    }

    func reconfigure() {
        fetchedStopsList = nil
        // Une nouvelle clé ou un nouvel arrêt se tente tout de suite, sans le retrait d'échec.
        state.consecutiveFailures = 0
        state.lastFailure = nil
        if configurationProblem() != nil {
            settleNotConfigured()
            return
        }
        if case .notConfigured = health { health = .loading }
        if board == nil { status = .idle }
    }

    private func performRefresh(force: Bool, minimumInterval: TimeInterval?) async {
        guard let key = currentKey(), !choices.isEmpty else {
            settleNotConfigured()
            return
        }
        if loadLedger().refusedKeyFingerprint == fingerprint(key) {
            settle(error: .unauthorized)
            return
        }
        let stops = choices
        let list = TransitRules.stopsList(stops)
        if list != fetchedStopsList {
            // Arrêts changés dans les Réglages : les anciens passages ne valent plus rien.
            state.lastSchedules = nil
            state.schedulesExpireAt = nil
            if fetchedStopsList != nil { board?.departures = [] }
        }
        let plan = TransitFetchPlanner.plan(now: clock.now, state: state, refreshSeconds: settings.value.trips.refreshSeconds,
                                            minimumInterval: minimumInterval, force: force)
        guard !plan.isEmpty else { return }
        if board == nil { status = .loading }

        var departures = board?.departures ?? []
        var disruptions = board?.disruptions ?? []
        var failure: TisseoError?
        var received = false

        if plan.schedules {
            do {
                try spend()
                let result = try await client.schedules(stops: stops, key: key)
                departures = result.departures
                state.lastSchedules = clock.now
                state.schedulesExpireAt = result.expiresAt
                fetchedStopsList = list
                received = true
                Log.trips.info("Tisséo : \(result.departures.count) passages reçus")
            } catch {
                failure = error
            }
        }
        if plan.messages, failure == nil {
            do {
                try spend()
                disruptions = try await client.messages(key: key)
                state.lastMessages = clock.now
                received = true
                Log.trips.info("Tisséo : \(disruptions.count) messages reçus")
            } catch {
                failure = error
            }
        }
        if received || board != nil {
            board = TransitBoard(departures: departures, disruptions: disruptions,
                                 fetchedAt: received ? clock.now : (board?.fetchedAt ?? clock.now))
        }
        if let failure {
            note(failure, key: key)
            settle(error: failure)
        } else {
            state.consecutiveFailures = 0
            state.lastFailure = nil
            health = .ok
            status = .loaded
        }
    }

    // MARK: Réglages

    func searchStops(_ term: String) async throws(TisseoError) -> [TransitStop] {
        guard let term = TransitSettingsRules.searchTerm(term) else { throw .searchTooShort }
        guard let key = currentKey() else { throw .missingKey }
        try spend()
        do {
            return try await client.search(term: term, key: key)
        } catch {
            note(error, key: key)
            throw error
        }
    }

    func routes(at stop: TransitStop) async throws(TisseoError) -> [TransitRoute] {
        guard let key = currentKey() else { throw .missingKey }
        try spend()
        do {
            return try await client.routes(stop: stop, key: key)
        } catch {
            note(error, key: key)
            throw error
        }
    }

    /// Un seul appel, compté : la liste des messages réseau, qui ne dépend d'aucun arrêt.
    func testConnection() async -> TransitTestOutcome {
        guard let key = currentKey() else {
            return TransitTestOutcome(success: false, message: TisseoError.missingKey.message)
        }
        do {
            try spend()
            let messages = try await client.messages(key: key)
            clearRefusal()
            let count = messages.count
            let detail = count == 0 ? "aucun message réseau en cours" : "\(count) message\(count > 1 ? "s" : "") réseau en cours"
            var text = "Clé acceptée par Tisséo, \(detail)."
            if choices.isEmpty { text += " Choisir maintenant un arrêt." }
            return TransitTestOutcome(success: true, message: text)
        } catch {
            note(error, key: key)
            return TransitTestOutcome(success: false, message: error.message)
        }
    }

    // MARK: Budget et erreurs

    private func spend() throws(TisseoError) {
        var ledger = loadLedger()
        guard ledger.hasBudget else { throw .dailyLimit }
        ledger.requests += 1
        do {
            try store.save(ledger, key: Self.ledgerKey)
        } catch {
            // Sans compteur enregistré, pas d'appel : le budget doit survivre à un redémarrage.
            Log.trips.error("Compteur d'appels Tisséo non enregistré : \(error.localizedDescription, privacy: .public)")
            throw .dailyLimit
        }
        requestsToday = ledger.requests
    }

    private func loadLedger() -> TransitRequestLedger {
        var ledger = store.load(TransitRequestLedger.self, key: Self.ledgerKey) ?? TransitRequestLedger()
        ledger.roll(today: time.startOfDay(clock.now))
        return ledger
    }

    private func note(_ error: TisseoError, key: String) {
        Log.trips.error("Tisséo en échec : \(error.message, privacy: .public)")
        state.consecutiveFailures += 1
        state.lastFailure = clock.now
        guard error == .unauthorized else { return }
        var ledger = loadLedger()
        ledger.refusedKeyFingerprint = fingerprint(key)
        try? store.save(ledger, key: Self.ledgerKey)
    }

    private func clearRefusal() {
        var ledger = loadLedger()
        guard ledger.refusedKeyFingerprint != nil else { return }
        ledger.refusedKeyFingerprint = nil
        try? store.save(ledger, key: Self.ledgerKey)
        state.consecutiveFailures = 0
        state.lastFailure = nil
    }

    // MARK: État

    private func currentKey() -> String? {
        secrets.string(for: .tisseoKey).flatMap(TransitSettingsRules.normalizedKey)
    }

    private func fingerprint(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private func configurationProblem() -> String? {
        if currentKey() == nil { return "Saisir la clé Tisséo dans Réglages, Trajets." }
        if choices.isEmpty { return "Choisir un arrêt dans Réglages, Trajets." }
        return nil
    }

    private func settleNotConfigured() {
        board = nil
        fetchedStopsList = nil
        status = .idle
        health = .notConfigured(configurationProblem() ?? "")
    }

    private func settle(error: TisseoError) {
        let text = error.message
        health = error == .unauthorized || error == .dailyLimit ? .unavailable(text) : .degraded(text)
        status = board == nil ? .failed(text) : .stale(text)
    }
}
